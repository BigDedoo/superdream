"""Drives superdream-classic.exe as a user would: real window, posted keys, kill.

  python windows/host/tests/classic_live.py BIN_DIR ROM_DIR

Uses a temporary data folder. A small window appears for about 25 seconds.
"""
import ctypes, ctypes.wintypes as w, os, pathlib, subprocess, sys, tempfile, time
import struct

user = ctypes.WinDLL("user32")
user.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]
exe, roms = pathlib.Path(sys.argv[1]).resolve() / "superdream-classic.exe", pathlib.Path(sys.argv[2]).resolve()
data = pathlib.Path(tempfile.mkdtemp(prefix="sd-classic-"))
env = {**os.environ, "SD_DATA": str(data)}


def window(pid):
    found = []
    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def visit(h, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(h, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(h): found.append(h)
        return True
    for _ in range(100):
        user.EnumWindows(visit, 0)
        if found: return found[0]
        time.sleep(0.05)
    raise SystemExit("no window")


def start(*arguments, **extra):
    p = subprocess.Popen([str(exe), *map(str, arguments)], env={**env, **extra}, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p, window(p.pid)


def key(h, code, hold=0.1):
    scan = user.MapVirtualKeyW(code, 0) << 16
    extended = 1 << 24 if code in (0x25, 0x26, 0x27, 0x28) else 0
    user.PostMessageW(h, 0x100, code, 1 | scan | extended)
    time.sleep(hold)
    user.PostMessageW(h, 0x101, code, 0xC0000001 | scan | extended)
    time.sleep(0.15)


def expect(name, good, detail=""):
    print(("ok    " if good else "FAIL  ") + name, detail)
    expect.failed |= not good
expect.failed = False

# F8 first, so that the test does not depend on keyboard focus.
p, h = start(roms / "battery.gba")
time.sleep(0.5); key(h, 0x77); time.sleep(3)
p.kill(); p.wait()
save, = data.glob("*.sav")
first = struct.unpack("<H", save.read_bytes()[:2])[0]
expect("battery save survives TerminateProcess", first >= 96, f"counter {first}")
expect("no resume state after a kill", not list(data.glob("*-v1.state")))

p, h = start()  # the recent game, by itself
time.sleep(3); key(h, 0x74)  # F5
states = list(data.glob("States/*/slot0.state"))
expect("recent game reopened and F5 wrote a state", len(states) == 1, str(states and states[0].stat().st_size))
second = struct.unpack("<H", save.read_bytes()[:2])[0]
expect("save continued from the killed session", second > first, f"{first} -> {second}")
expect("save was backed up on open", len(list(data.glob("SaveBackups/*/*.sav"))) == 1)
time.sleep(1.5); before = struct.unpack("<H", save.read_bytes()[:2])[0]
key(h, 0x78); time.sleep(0.7)  # F9
after = struct.unpack("<H", save.read_bytes()[:2])[0]
expect("F9 went back in time", after < before, f"{before} -> {after}")
expect("undo state kept", len(list(data.glob("States/*/undo.state"))) == 1)
key(h, 0x7B)  # F12
expect("F12 wrote a screenshot", len(list(data.glob("Screenshots/*.png"))) == 1)
key(h, 0x50); frozen = save.read_bytes()[:2]; time.sleep(1.2)
expect("P pauses", save.read_bytes()[:2] == frozen); key(h, 0x50)
key(h, 0x7A); time.sleep(1); rect = w.RECT(); user.GetWindowRect(h, ctypes.byref(rect))
expect("F11 covers the display", rect.right - rect.left == user.GetSystemMetrics(0) or rect.right - rect.left > 1000, f"{rect.right - rect.left}x{rect.bottom - rect.top}")
key(h, 0x7A); time.sleep(0.5)
user.PostMessageW(h, 0x10, 0, 0)  # WM_CLOSE
expect("closes cleanly", p.wait(10) == 0)
expect("position kept on exit", len(list(data.glob("*-v1.state"))) == 1)

raw = data / "sound.raw"
p = subprocess.run([str(exe), str(roms / "battery.gba"), "--frames", "1200", "--windowed", "--stats", "--record", str(raw)], text=True, capture_output=True, env=env)
print("     ", p.stdout.strip())
rate = int(p.stdout.split("device ")[1].split()[0])
import numpy
pcm = numpy.fromfile(raw, "<f4")
loud = numpy.flatnonzero(abs(pcm) > 0.02)
body = pcm[loud[0] + 4800:loud[-1] - 9600]
rises = numpy.flatnonzero((body[:-1] < 0) & (body[1:] >= 0))
gaps = numpy.diff(rises)
expect("steady tone, no gaps or repeats", gaps.min() > 105 and gaps.max() < 113, f"{len(body) / rate:.1f} s, {rate / gaps.mean():.2f} Hz, period {gaps.min()}..{gaps.max()} samples")
sys.exit(expect.failed)
