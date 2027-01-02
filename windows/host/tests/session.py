"""Run ios/Tests/test_session.py on Windows: the iOS session, its quick resumes and the core over the Windows file layer.

  python windows/host/tests/session.py [-v] [Session.test_name ...]      (after windows/setup.py)

The test cases are the originals. Only building the probe, starting it and clearing an extended attribute differ.
"""
import importlib.util, os, pathlib, subprocess, sys, types, unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
import build, transform  # noqa: E402

spec = importlib.util.spec_from_file_location("test_session", build.IOS / "Tests/test_session.py")
original = importlib.util.module_from_spec(spec)
spec.loader.exec_module(original)
probe = build.OUT / "tests/session.exe"
env, mods = build.environment(), build.modules()


def make():
    shims = [*build.closure(mods, "PlatformKit")]
    for name in [*shims, "Driver"]:
        failed, text = build.build(mods, name, False, 3, env)
        if failed: sys.exit(f"{name}: {text}")
    lib, parts = build.OUT / "lib", [mods[n] for n in ["PlatformKit", *shims, "Driver"]]
    probe.parent.mkdir(parents=True, exist_ok=True)
    sources = [transform.transform(s, build.OUT / "src") for s in mods["PlatformKit"].swift]
    archives = [lib / f"{n}.lib" for n in [*shims, "Driver"] if (lib / f"{n}.lib").exists()]
    links = dict.fromkeys(str(l) if "." in str(l) else f"-l{l}" for p in parts for l in p.link)
    log = build.LOG / "session.txt"
    if build.run(["swiftc", "-swift-version", "5", "-suppress-warnings", "-static", "-module-name", "PlatformKit", "-I", lib,
                  *(x for p in parts for i in p.include for x in ("-I", i)), *sources, build.IOS / "Tests/SessionProbe.swift",
                  *archives, *links, "-o", probe], log, env): sys.exit(log.read_text("utf-8")[-6000:])


def run(command, **options):
    """xattr -c FILE removes the streams that stand in for extended attributes."""
    if command[0] != "xattr": return subprocess.run(command, **options)
    os.remove(f"{command[2]}:com.superdream.battery")


original.subprocess = types.SimpleNamespace(**{**vars(subprocess), "run": run})


class Session(original.Session):
    __unittest_skip__ = False

    @classmethod
    def setUpClass(cls):
        work = original.tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.work = pathlib.Path(work.name)

    def play(self, *steps):
        done = subprocess.run([probe, self.storage, self.rom, *steps], env=env, capture_output=True, encoding="utf-8", timeout=60)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return done.stdout


if __name__ == "__main__":
    make()
    unittest.main()
