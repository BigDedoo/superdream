"""Checks the import of personal models with models that this script makes itself: colored boxes with an embedded PNG.

  python windows/host/tests/models.py BIN_DIR GAME.gba DATA_DIR

DATA_DIR needs the installed graphics, see SD_DATA. Use a copy: the checks add and remove models in it.
"""
import json, os, pathlib, struct, subprocess, sys, tempfile, zipfile, zlib

failures = 0


def expect(name, good, detail=""):
    global failures
    failures += not good
    print(("ok    " if good else "FAIL  ") + name, detail)


def png(size=64):
    """Yellow and violet squares, unlike anything in the public graphics."""
    rows = b"".join(b"\0" + b"".join(b"\xff\xe0\x10" if (x // 8 + y // 8) % 2 else b"\x90\x10\xe0" for x in range(size)) for y in range(size))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", size, size, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def glb(boxes):
    """One mesh of boxes, each given by its lowest and highest corner."""
    points, normals, uvs, indices = [], [], [], []
    for low, high in boxes:
        for axis in range(3):
            for side in (0, 1):
                a, b = (axis + 1) % 3, (axis + 2) % 3
                first = len(points)
                for u, v in ((0, 0), (1, 0), (1, 1), (0, 1)):
                    p, n = [0] * 3, [0] * 3
                    p[axis], p[a], p[b], n[axis] = (low, high)[side][axis], (low, high)[u][a], (low, high)[v][b], side * 2 - 1
                    points.append(p); normals.append(n); uvs.append((u, v))
                indices += [first + i for i in ((0, 1, 2, 0, 2, 3) if side else (0, 2, 1, 0, 3, 2))]
    flat = lambda rows: struct.pack(f"<{sum(map(len, rows))}f", *(x for r in rows for x in r))
    blocks, views, data = [flat(points), flat(normals), flat(uvs), struct.pack(f"<{len(indices)}H", *indices), png()], [], b""
    for block in blocks:
        views.append({"buffer": 0, "byteOffset": len(data), "byteLength": len(block)})
        data += block + b"\0" * (-len(block) % 4)
    accessor = lambda view, count, kind, number=5126, **more: {"bufferView": view, "count": count, "type": kind, "componentType": number, **more}
    scene = {
        "asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
        "accessors": [
            accessor(0, len(points), "VEC3", min=[min(p[i] for p in points) for i in range(3)], max=[max(p[i] for p in points) for i in range(3)]),
            accessor(1, len(points), "VEC3"), accessor(2, len(points), "VEC2"), accessor(3, len(indices), "SCALAR", 5123)],
        "materials": [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}], "textures": [{"source": 0}],
        "images": [{"bufferView": 4, "mimeType": "image/png"}], "bufferViews": views, "buffers": [{"byteLength": len(data)}]}
    text = json.dumps(scene).encode()
    text += b" " * (-len(text) % 4)
    return struct.pack("<3I", 0x46546C67, 2, 28 + len(text) + len(data)) + struct.pack("<2I", len(text), 0x4E4F534A) + text + struct.pack("<2I", len(data), 0x004E4942) + data


ROBOT = [((-.5, 0, -.3), (-.1, .8, .3)), ((.1, 0, -.3), (.5, .8, .3)), ((-.7, .8, -.5), (.7, 2, .5)), ((-.4, 2.1, -.4), (.4, 2.8, .4))]


def write(folder):
    (folder / "shiny").mkdir(parents=True)
    for name in ("265.glb", "Poochyena.glb", "shiny/270.glb", "Nobody.glb"):
        (folder / name).write_bytes(glb(ROBOT))
    (folder / "025.glb").write_bytes(glb([((0, 0, 0), (1, 1, 0))]))  # flat
    (folder / "150.glb").write_bytes(glb(ROBOT)[:-40])  # incomplete
    (folder / "readme.txt").write_text("not a model")


def main():
    exe, game, data = (pathlib.Path(a).resolve() for a in sys.argv[1:4])

    def run(*options):
        p = subprocess.run([str(exe / "superdream.exe"), str(game), "--frames", "2", "--size", "320x180", *map(str, options)],
                           env={**{k: v for k, v in os.environ.items() if k != "SD_CONTENT"}, "SD_DATA": str(data)}, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
        return p.returncode, p.stdout

    pack = next((data / "Packs").iterdir())
    used = lambda: json.loads((pack / "active.json").read_text())
    with tempfile.TemporaryDirectory() as scratch:
        models = pathlib.Path(scratch) / "my models ü"
        write(models)
        code, _ = run("--remove-models")
        public = used()
        expect("the public graphics open", code == 0)
        code, text = run("--import", models)
        expect("a folder", code == 0 and "installed 0 that move and 3 in one pose" in text, text.strip())
        expect("names without a Pokémon are counted", "5 matches, 1 unknown" in text)
        expect("unusable files are named", text.count("models: skipped") == 2 and "Pikachu" in text and "Mewtwo" in text)
        expect("the public graphics stay underneath", used()["generation"] != public["generation"] and used()["base"] == public["base"])
        code, text = run("--import", models / "265.glb", "--import", models / "Poochyena.glb", "--only", "Wurmple")
        expect("one of two files", code == 0 and "1 chosen" in text and "and 1 in one pose" in text, text.strip())
        with zipfile.ZipFile(models / "all.zip", "w", zipfile.ZIP_DEFLATED) as z:
            for file in models.rglob("*.glb"): z.write(file, file.relative_to(models))
        code, text = run("--import", models / "all.zip", "--only", "255-265")
        expect("a zip and a range", code == 0 and "2 chosen" in text, text.strip())
        code, text = run("--import", models / "Nobody.glb")
        expect("nothing to import is an error", code == 1 and "No model fits" in text, text.strip())
        code, text = run("--import", models / "missing.glb")
        expect("a missing file is an error", code == 1, text.strip())
        code, text = run("--remove-models")
        expect("removing them brings the public graphics back", code == 0 and used()["generation"] == public["generation"] and not used()["layers"], text.strip())
    print("All checks passed" if not failures else f"{failures} failed")
    sys.exit(failures > 0)


if __name__ == "__main__": main()
