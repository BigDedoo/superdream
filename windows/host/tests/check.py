"""Checks superdream-classic.exe without a window: input, resuming and saves.

  python windows/host/tests/check.py BIN_DIR ROM_DIR

"python windows/setup.py check" builds everything and runs this. Each check has a
temporary data folder. Every step is a new process, so nothing survives in memory.
"""
import hashlib, os, pathlib, re, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

exe, roms = pathlib.Path(sys.argv[1]).resolve() / "superdream-classic.exe", pathlib.Path(sys.argv[2]).resolve()
SUNSEED, BATTERY = roms / "Sunseed.gba", roms / "Battery.gba"
# Fly right and down to the first flower, then up.
FLIGHT = "60 RIGHT\n100 RIGHT+DOWN\n130 DOWN\n150 -\n170 UP+LEFT\n200 -\n"
failures = 0


def expect(name, good, detail=""):
    global failures
    failures += not good
    print(("ok    " if good else "FAIL  ") + name, detail)


class Data:
    """One player's data folder."""
    def __init__(self, root, name):
        self.folder = root / name
        self.folder.mkdir()
        self.runs = 0

    def run(self, rom, frames, *options, tape=None):
        """Returns the exit code, whether the game resumed, and the last picture."""
        self.runs += 1
        picture = self.folder / f"picture{self.runs}.png"
        command = [exe, rom, "--frames", frames, "--screenshot", picture, *options]
        if tape is not None:
            (self.folder / "tape.txt").write_text(tape)
            command += ["--input", self.folder / "tape.txt"]
        p = subprocess.run([str(c) for c in command], env={**os.environ, "SD_DATA": str(self.folder)}, capture_output=True, text=True, timeout=60)
        return p.returncode, p.stdout.startswith("resumed"), picture.read_bytes() if picture.exists() else b""

    def file(self, rom, suffix):
        return self.folder / (hashlib.sha1(rom.read_bytes()).hexdigest() + suffix)

    def counter(self):
        return struct.unpack("<H", self.file(BATTERY, ".sav").read_bytes()[:2])[0]


def shift(tape, frames):
    """The rest of a tape after some frames, including the keys held at that time."""
    steps = [(int(f), keys) for f, keys in (line.split() for line in tape.splitlines())]
    held = ([keys for f, keys in steps if f <= frames] or ["-"])[-1]
    return "".join(f"{f} {keys}\n" for f, keys in [(0, held), *((f - frames, keys) for f, keys in steps if f > frames)])


def sunseed(root):
    revision = re.search(r'revision = "(\w{40})"', (pathlib.Path(__file__).resolve().parents[3] / "ios/Packages/Grove/Package.swift").read_text("utf-8"))[1]
    expect("Sunseed is the revision the Grove package expects", hashlib.sha1(SUNSEED.read_bytes()).hexdigest() == revision, revision)

    d = Data(root, "input")
    code, _, still = d.run(SUNSEED, 240)
    expect("Sunseed runs and draws", code == 0 and len(still) > 1000)
    flown = d.run(SUNSEED, 240, tape=FLIGHT)[2]
    expect("the D-pad moves the bee", flown != still)
    expect("the same input gives the same picture", d.run(SUNSEED, 240, tape=FLIGHT)[2] == flown)
    pictures = {key: d.run(SUNSEED, 100, tape=f"60 {key}\n")[2] for key in ("UP", "DOWN", "LEFT", "RIGHT")}
    expect("the four directions differ", len(set(pictures.values())) == 4)

    d = Data(root, "resume")
    d.run(SUNSEED, 120, "--suspend", tape=FLIGHT)  # exit with keys held, in mid-flight
    code, resumed, picture = d.run(SUNSEED, 120, "--resume", "--suspend", tape=shift(FLIGHT, 120))
    expect("relaunching continues from the exact frame", code == 0 and resumed and picture == flown)
    long = Data(root, "long").run(SUNSEED, 300, tape=FLIGHT)[2]
    code, resumed, picture = d.run(SUNSEED, 60, "--resume", tape=shift(FLIGHT, 240))
    expect("a second relaunch continues again", code == 0 and resumed and picture == long)


def saves(root):
    # An in-game save after the kept place, then a crash, a relaunch and another save.
    d = Data(root, "crash")
    d.run(BATTERY, 200, "--suspend")
    kept = d.counter()
    code, resumed, _ = d.run(BATTERY, 200, "--resume")  # no --suspend: ends like a crash
    crashed = d.counter()
    expect("the battery save continues after a relaunch", code == 0 and resumed and crashed > kept, f"{kept} -> {crashed}")
    code, resumed, _ = d.run(BATTERY, 10, "--resume")
    expect("after a crash the newer battery save wins", code == 0 and not resumed and d.counter() >= crashed, f"{crashed} -> {d.counter()}")
    d.run(BATTERY, 200, "--resume", "--suspend")
    again = d.counter()
    expect("saving again keeps and extends that progress", again > crashed, f"{crashed} -> {again}")
    code, resumed, _ = d.run(BATTERY, 200, "--resume")
    expect("a clean exit resumes again", code == 0 and resumed and d.counter() > again, f"{again} -> {d.counter()}")
    backups = {p.read_bytes() for p in d.folder.glob("SaveBackups/*/*.sav")}
    expect("earlier saves are backed up", len(backups) >= 2, f"{len(backups)} distinct")


def damage(root):
    fresh = Data(root, "fresh").run(SUNSEED, 100, tape=FLIGHT)[2]

    def relaunch(name, change):
        d = Data(root, name)
        d.run(SUNSEED, 120, "--suspend", tape=FLIGHT)
        state = d.file(SUNSEED, "-v1.state")
        state.write_bytes(change(state.read_bytes()))
        return d, state

    def stamp(d, state):
        digests = [hashlib.sha256(p.read_bytes()).hexdigest() for p in (state, d.file(SUNSEED, ".sav"))]
        d.file(SUNSEED, "-v1.state.sha256").write_text(" ".join(digests))

    for name, change in (("a truncated state", lambda b: b[:1000]), ("an empty state", lambda b: b""), ("a changed state", lambda b: b[:-1] + bytes([b[-1] ^ 1]))):
        d, state = relaunch(name, change)
        code, resumed, picture = d.run(SUNSEED, 100, "--resume", tape=FLIGHT)
        expect(f"{name} is ignored", code == 0 and not resumed and picture == fresh)
    # These pass the stamp, so the core itself has to refuse them.
    for name, change in (("a short state", lambda b: b[:1000]), ("a state of another game", lambda b: bytes(len(b)))):
        d, state = relaunch(name, change)
        stamp(d, state)
        code, resumed, picture = d.run(SUNSEED, 100, "--resume", tape=FLIGHT)
        expect(f"the game restarts cleanly after the core refuses {name}", code == 0 and not resumed and picture == fresh)

    d, state = relaunch("no stamp", lambda b: b)
    d.file(SUNSEED, "-v1.state.sha256").unlink()
    os.utime(d.file(SUNSEED, ".sav"), (1, 1))
    expect("a state without a stamp resumes if it is newer than the save", d.run(SUNSEED, 1, "--resume")[1])
    os.utime(state, (0, 0))
    expect("a state without a stamp is ignored if it is older", not d.run(SUNSEED, 1, "--resume")[1])

    d = Data(root, "files")
    (d.folder / "notes.gba").write_bytes(b"not a game" * 100)
    expect("a file that is not a game is refused", d.run(d.folder / "notes.gba", 10)[0] == 2)
    expect("a missing file is refused", d.run(d.folder / "missing.gba", 10)[0] == 2)


with tempfile.TemporaryDirectory(prefix="sd-check-") as tmp:
    with ThreadPoolExecutor() as pool:  # the groups share nothing
        list(pool.map(lambda group: group(pathlib.Path(tmp)), (sunseed, saves, damage)))
print(f"{failures} failed" if failures else "All checks passed")
sys.exit(bool(failures))
