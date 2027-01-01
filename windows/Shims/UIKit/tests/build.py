"""Builds and runs the UIKit and QuartzCore tests. Usage: SD_OUT=... python windows/Shims/UIKit/tests/build.py"""
import importlib.util, os, pathlib, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2]))
spec = importlib.util.spec_from_file_location("build", HERE.parents[2] / "build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
mods, env = build.modules(), build.environment()
order = [*build.closure(mods, "UIKit"), "UIKit"]
for name in order:
    r, text = build.build(mods, name, False, 3, env)
    print(name, text)
    if r: sys.exit(1)
out, lib = build.OUT / "tests/uikit.exe", build.OUT / "lib"
out.parent.mkdir(parents=True, exist_ok=True)
libraries = dict.fromkeys(l for n in order for l in mods[n].link)
includes = [x for n in order for i in mods[n].include for x in ("-I", i)]
log = build.LOG / "uikittests.txt"
if build.run(["swiftc", "-swift-version", "5", "-suppress-warnings", "-static", "-I", lib, *includes, *sorted(HERE.glob("*.swift")), *(lib / f"{n}.lib" for n in order if (lib / f"{n}.lib").exists()),
              *(l if "." in l else f"-l{l}" for l in libraries), "-o", out], log, env): sys.exit(log.read_text("utf-8")[-5000:])
env |= {k: v for k, v in os.environ.items() if k.startswith("SD_")}
env.setdefault("SD_SHADERS", str(build.LOCAL / "shaders"))
sys.exit(subprocess.run([out, *sys.argv[1:]], env=env).returncode)
