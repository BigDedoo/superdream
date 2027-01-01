"""Exercise Emerald's Swift move dispatch without a cartridge or graphics."""
from pathlib import Path
import subprocess
import tempfile
import unittest

IOS = Path(__file__).resolve().parents[1]
SOURCE = IOS / "Packages" / "Emerald" / "Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class MoveCueTests(unittest.TestCase):
    def test_announcements(self):
        # Compile the real enum and cue reader without the renderer. The only
        # stub is for the unrelated delayed-hit path (move ID zero).
        beat = (SOURCE / "BattleBeat.swift").read_text().split("  let move: Move\n", 1)[0]
        pace = (SOURCE / "MovePace.swift").read_text().split("struct StrikeClock {", 1)[0]
        probe = beat + """
          static func doomBlink(_ f: BattleFrame) -> Bool { false }
        }
        """ + pace + """
        typealias Move = BattleBeat.Move
        let mapped = (1...354).compactMap { Move.cartridge(Int32($0)) }
        precondition(mapped.count == 354 && Set(mapped) == Set(Move.allCases))
        precondition(Move.cartridge(0) == nil && Move.cartridge(355) == nil)
        precondition(Move.cartridge(-1) == nil && Move.cartridge(354) == .psychoBoost)
        precondition(Move.cartridge(10) == .scratch && Move.cartridge(71) == .absorb)

        var gate = MoveAnnouncement()
        var f = BattleFrame()
        f.move = 33
        f.attacker = 0
        f.printerOwner = 0
        f.battlers.0.stringID = 4
        precondition(gate.sample(StrikeCue(f)) == nil)
        f.printing = true
        precondition(StrikeCue(f).side == 1 && gate.sample(StrikeCue(f)) == .tackle)
        precondition(gate.sample(StrikeCue(f)) == nil)
        f.printing = false
        f.battlers.0.command = Int32(BattleAnimateMove)
        precondition(gate.sample(StrikeCue(f)) == nil)
        var restored = MoveAnnouncement()
        precondition(restored.sample(StrikeCue(f)) == .tackle)
        f.battlers.0.command = Int32(BattlePrint)
        f.printing = true
        precondition(gate.sample(StrikeCue(f)) == .tackle)
        f.attacker = 1
        precondition(StrikeCue(f).side == -1 && gate.sample(StrikeCue(f)) == .tackle)
        f.move = 45
        precondition(gate.sample(StrikeCue(f)) == .growl)
        f.attacker = -1
        precondition(gate.sample(StrikeCue(f)) == nil)
        """
        with tempfile.TemporaryDirectory() as work:
            main = Path(work) / "main.swift"
            main.write_text(probe)
            exe = main.with_suffix("")
            subprocess.run(["swiftc", "-I", IOS / "Platform/Core", "-import-objc-header",
                            SOURCE / "BattleReader.h", main, "-o", exe], check=True)
            subprocess.run([exe], check=True)
