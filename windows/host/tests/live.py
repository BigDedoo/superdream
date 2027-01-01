"""Drives superdream-classic.exe as a user would: a real window, keys, a gamepad and a kill.

  python windows/host/tests/live.py BIN_DIR ROM_DIR

Uses a temporary data folder. A small window appears for about 20 seconds,
without taking the keyboard focus. Needs a desktop session.
"""
import ctypes, ctypes.wintypes as w, os, pathlib, struct, subprocess, sys, tempfile, time

user = ctypes.WinDLL("user32")
user.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]
exe, roms = pathlib.Path(sys.argv[1]).resolve() / "superdream-classic.exe", pathlib.Path(sys.argv[2]).resolve()
failures = 0


def expect(name, good, detail=""):
    global failures
    failures += not good
    print(("ok    " if good else "FAIL  ") + name, detail, flush=True)


def wait(condition, seconds=10):
    end = time.monotonic() + seconds
    while not (value := condition()) and time.monotonic() < end:
        time.sleep(0.05)
    return value


def window(pid):
    found = []
    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def visit(h, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(h, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(h): found.append(h)
        return True
    user.EnumWindows(visit, 0)
    return found and found[0]


def key(h, code):
    scan = user.MapVirtualKeyW(code, 0) << 16
    user.PostMessageW(h, 0x100, code, 1 | scan)
    time.sleep(0.1)
    user.PostMessageW(h, 0x101, code, 0xC0000001 | scan)
    time.sleep(0.15)


with tempfile.TemporaryDirectory(prefix="sd-live-") as tmp:
    data = pathlib.Path(tmp)
    env = {**os.environ, "SD_DATA": tmp, "SDL_WINDOW_ACTIVATE_WHEN_SHOWN": "0"}

    def start(*arguments):
        p = subprocess.Popen([str(a) for a in (exe, *arguments)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        h = wait(lambda: window(p.pid))
        if not h:
            p.kill()
            sys.exit("No window appeared")
        return p, h

    def counter():
        saves = list(data.glob("*.sav"))
        raw = saves[0].read_bytes()[:2] if saves else b""
        return struct.unpack("<H", raw)[0] if len(raw) == 2 and raw != b"\xff\xff" else 0

    p, h = start(roms / "Battery.gba")
    time.sleep(0.5)
    key(h, 0x77)  # F8: run without the focus
    saved = wait(lambda: counter() >= 96 and counter())
    p.kill(); p.wait()  # TerminateProcess
    killed = counter()
    expect("the battery save survives a kill", saved and killed >= saved, f"counter {killed}")

    p, h = start()  # the recent game, by itself
    expect("the recent game reopens and saves on", wait(lambda: counter() > killed), f"{killed} -> {counter()}")
    user.PostMessageW(h, 0x10, 0, 0)  # WM_CLOSE
    expect("the window closes cleanly", p.wait(10) == 0)
    closed = counter()
    expect("closing keeps the place", len(list(data.glob("*-v1.state"))) == 1)

    p, h = start()
    wait(lambda: counter() > closed + 64)
    p.kill(); p.wait()
    killed = counter()
    p, h = start()  # the kept place is now older than the battery save
    time.sleep(1)
    expect("a kill after a resume loses no saved progress", killed > closed and counter() >= killed, f"{closed} -> {killed} -> {counter()}")
    expect("saving continues from there", wait(lambda: counter() > killed), f"{killed} -> {counter()}")
    key(h, 0x50)  # P
    frozen = counter(); time.sleep(1.2)
    expect("P pauses", counter() == frozen)
    user.PostMessageW(h, 0x10, 0, 0)
    expect("a paused game closes cleanly", p.wait(10) == 0)

    def picture(name, *options):
        file = data / name
        result = subprocess.run([str(a) for a in (exe, roms / "Sunseed.gba", "--frames", 150, "--windowed", "--stats", "--screenshot", file, *options)],
                                env=env, capture_output=True, text=True, timeout=60)
        return file.read_bytes() if file.exists() else b"", result.stdout
    (data / "tape.txt").write_text("40 RIGHT+DOWN\n")
    still, stats = picture("still.png")
    moved, _ = picture("moved.png", "--pad", "--input", data / "tape.txt")
    expect("Sunseed plays in real time with sound", "audio underruns 0" in stats, stats.strip())
    expect("a gamepad plugged in late moves the bee", still and moved and still != moved)

print(f"{failures} failed" if failures else "All checks passed")
sys.exit(bool(failures))
