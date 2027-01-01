"""Compiles the compositor's shaders: python build_shaders.py <slangc> <output directory>

Writes the .spv files and merges this directory's Compositor.json into <output>/shaders.json."""
import json, pathlib, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
slangc, out = sys.argv[1], pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
for entry, stage in (("ca_vertex", "vertex"), ("ca_fragment", "fragment")):
    subprocess.run([slangc, here / "Compositor.slang", "-target", "spirv", "-profile", "spirv_1_6", "-entry", entry,
                    "-stage", stage, "-O2", "-o", out / f"{entry}.spv"], check=True)
index = out / "shaders.json"
merged = json.loads(index.read_text()) if index.exists() else {"functions": {}}
merged["functions"].update(json.loads((here / "Compositor.json").read_text())["functions"])
index.write_text(json.dumps(merged, indent=1))
