"""Compiles the GLSL shaders of the Metal tests by the GPU contract."""
import json, pathlib, re, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
STAGES = {"vert": "vertex", "frag": "fragment", "comp": "kernel"}


def sampler(name, binding):
    base = {"binding": binding, "index": None, "min": "linear", "mag": "linear", "mip": "linear", "address": "repeat", "compare": None, "maxAnisotropy": 1, "normalized": True}
    if name == "given": base["index"] = 1
    if name == "compare": base.update(compare="less_equal", mip="none", address="clamp_to_edge")
    return base


def compile(glslang, folder):
    """Writes the SPIR-V files and shaders.json to the folder."""
    folder.mkdir(parents=True, exist_ok=True)
    functions = {}
    common = (HERE / "shaders/contract.glsl").read_text()
    for f in sorted((HERE / "shaders").glob("*.*")):
        stage = f.suffix[1:]
        if stage not in STAGES: continue
        body = f.read_text()
        source = folder / f.name
        source.write_text(common + "#line 1\n" + body, newline="\n")
        run = subprocess.run([glslang, "-V", "--target-env", "vulkan1.3", "-o", folder / f"{f.stem}.spv", source], capture_output=True, text=True)
        if run.returncode: sys.exit(run.stdout)
        if "MULTISAMPLED" in body:
            run = subprocess.run([glslang, "-V", "-DMULTISAMPLED", "--target-env", "vulkan1.3", "-o", folder / f"{f.stem}.ms.spv", source], capture_output=True, text=True)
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
    (folder / "shaders.json").write_text(json.dumps({"functions": functions}, indent=1))
