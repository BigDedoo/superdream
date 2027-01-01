"""Builds the tests of the Metal module. Usage: SD_OUT=... python windows/Shims/Metal/tests/build.py
Compiles the GLSL test shaders by the GPU contract, writes shaders.json and links metaltests.exe to <SD_OUT>/tests."""
import importlib.util, json, pathlib, re, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("build", HERE.parents[2] / "build.py")
build = importlib.util.module_from_spec(spec)
sys.path.insert(0, str(HERE.parents[2]))
spec.loader.exec_module(build)

OUT = build.OUT / "tests"
SHADERS = OUT / "shaders"
SHADERS.mkdir(parents=True, exist_ok=True)
STAGES = {"vert": "vertex", "frag": "fragment", "comp": "kernel"}


def sampler(name, binding):
    base = {"binding": binding, "index": None, "min": "linear", "mag": "linear", "mip": "linear", "address": "repeat", "compare": None, "maxAnisotropy": 1, "normalized": True}
    if name == "given": base["index"] = 1
    if name == "compare": base.update(compare="less_equal", mip="none", address="clamp_to_edge")
    return base


functions = {}
common = (HERE / "shaders/contract.glsl").read_text()
for f in sorted((HERE / "shaders").glob("*.*")):
    stage = f.suffix[1:]
    if stage not in STAGES: continue
    body = f.read_text()
    source = SHADERS / f.name
    source.write_text(common + "#line 1\n" + body, newline="\n")
    run = subprocess.run([build.vulkan_bin() / "glslangValidator.exe", "-V", "--target-env", "vulkan1.3", "-o", SHADERS / f"{f.stem}.spv", source], capture_output=True, text=True)
    if run.returncode: sys.exit(run.stdout)
    if "MULTISAMPLED" in body:
        run = subprocess.run([build.vulkan_bin() / "glslangValidator.exe", "-V", "-DMULTISAMPLED", "--target-env", "vulkan1.3", "-o", SHADERS / f"{f.stem}.ms.spv", source], capture_output=True, text=True)
        if run.returncode: sys.exit(run.stdout)
    first = 32 if stage == "frag" else 0
    textures = [{"index": int(b) - first, "binding": int(b), "kind": "storage" if "image" in t else "sampled", "dim": "2d", "sample": "float"}
                for b, t in re.findall(r"binding = (\d+)\) uniform (?:writeonly )?(\w*(?:texture|image)\w*)", body)]
    functions[f.stem] = {
        "stage": STAGES[stage], "spv": f.stem + ".spv", "buffers": sorted({int(n) for n in re.findall(r"\b[VF]\((\d+)\)", body)}), "textures": textures,
        "samplers": [sampler(n, int(b)) for b, n in re.findall(r"binding = (\d+)\) uniform sampler\w* (\w+)", body)],
        "threadgroup": [int((re.findall(rf"local_size_{a} = (\d+)", body) or [1])[0]) for a in "xyz"],
        "constants": [{"id": int(i), "type": t} for i, t in re.findall(r"constant_id = (\d+)\) const (\w+)", body)]}
functions["paint"]["writes"] = []
functions["fetchFragment"].update(textures=[], framebufferFetch=[{"color": 0, "binding": 112}], spvMultisampled="fetchFragment.ms.spv")
functions["sizedGrid"].update(threadgroupConstants=[2000, 2001, 2002], constants=[{"id": 5, "type": "uint", "definedId": 1005}])
(SHADERS / "shaders.json").write_text(json.dumps({"functions": functions}, indent=1))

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
