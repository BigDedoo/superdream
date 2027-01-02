"""Builds the tests of the Metal module. Usage: SD_OUT=... python windows/Shims/Metal/tests/build.py
Compiles the GLSL test shaders by the GPU contract, writes shaders.json and links metaltests.exe to <SD_OUT>/tests."""
import importlib.util, pathlib, sys
import testshaders

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("build", HERE.parents[2] / "build.py")
build = importlib.util.module_from_spec(spec)
sys.path.insert(0, str(HERE.parents[2]))
spec.loader.exec_module(build)

OUT = build.OUT / "tests"
SHADERS = OUT / "shaders"
testshaders.compile(build.vulkan_bin() / "glslangValidator.exe", SHADERS)

env = build.environment()
mods = build.modules()
for name in ("Metal",):
    r, text = build.build(mods, name, False, 3, env)
    print(name, text)
    if r: sys.exit(1)
lib = build.OUT / "lib"
log = build.LOG / "metaltests.txt"
command = ["swiftc", "-swift-version", "5", "-O", "-suppress-warnings", "-static", "-I", lib, "-I", HERE.parent / "include", "-j", "3", *sorted(HERE.glob("*.swift")),
           lib / "Metal.lib", *(f"-l{l}" for l in build.lines(HERE.parent / "link.txt")), "-lgdi32", "-o", OUT / "metaltests.exe"]
if build.run(command, log, env): sys.exit(log.read_text("utf-8")[-6000:])
print("built", OUT / "metaltests.exe")
