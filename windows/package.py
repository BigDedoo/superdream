"""Bundle the port: python windows/package.py [--out DIR] [--bin DIR] [--shaders DIR] [--zip] [--hardware DIR]

Collects the programs from <SD_OUT>/bin into a folder that runs on a PC without any developer tools:
both programs, every DLL they import that Windows does not have (Swift runtime, SDL3, Visual C++ runtime), the compiled
shaders, the photographs of the handheld, notices and a read-me. Fails if something is missing.

It never includes a cartridge image, a save, or the graphics pack, which the program downloads and verifies itself.
--hardware DIR only converts the photographs, for running from the build folder with SD_HARDWARE=DIR.

Needs Pillow and pillow-heif. Windows cannot decode the HEIC photographs without a codec from its store, so they
become PNG here. transform.py changes the names in DeckShell.swift to match.
"""
import argparse, hashlib, os, pathlib, shutil, struct, sys
import build

REPO, IOS, LOCAL = build.REPO, build.IOS, build.LOCAL
FORBIDDEN = {".gba", ".gbc", ".gb", ".sav", ".state", ".prismpack", ".dreampack", ".pdb"}


def imports(path):
    """Names in the import and delay-import tables of a 64-bit PE file."""
    data = path.read_bytes()
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    count, optional = struct.unpack_from("<H", data, pe + 6)[0], struct.unpack_from("<H", data, pe + 20)[0]
    if data[pe:pe + 4] != b"PE\0\0" or struct.unpack_from("<H", data, pe + 24)[0] != 0x20B:
        raise ValueError(f"{path} is not a 64-bit program")
    sections = [struct.unpack_from("<IIII", data, pe + 24 + optional + 40 * i + 8) for i in range(count)]
    def at(rva):
        for size, start, raw, offset in sections:
            if start <= rva < start + max(size, raw): return rva - start + offset
        raise ValueError(f"{path}: bad address")
    names = []
    for entry, stride, field in ((1, 20, 12), (13, 32, 4)):
        rva = struct.unpack_from("<I", data, pe + 24 + 112 + 8 * entry)[0]
        if not rva: continue
        row = at(rva)
        while name := struct.unpack_from("<I", data, row + field)[0]:
            start = at(name)
            names.append(data[start:data.index(b"\0", start)].decode("ascii"))
            row += stride
    return names


def runtime_folders():
    env = build.environment()
    swift = pathlib.Path(next(p for p in next(v for k, v in env.items() if k.upper() == "PATH").split(os.pathsep) if "Runtimes" in p))
    crt = sorted(pathlib.Path(env["VCToolsRedistDir"]).glob("x64/Microsoft.VC*.CRT"))
    return [*crt, swift]  # the newest C++ runtime serves both


def libraries(programs, folders):
    """Everything the programs import, directly or not, except what belongs to Windows."""
    system = pathlib.Path(os.environ["SystemRoot"]) / "System32"
    found, queue = {}, list(programs)
    while queue:
        current = queue.pop()
        for name in imports(current):
            key = name.lower()
            if key in found or key.startswith(("api-ms-", "ext-ms-")): continue
            local = next((f / name for f in folders if (f / name).exists()), None)
            if local:
                found[key] = local
                queue.append(local)
            elif key == "vulkan-1.dll" or (system / name).exists():
                found[key] = None
            else:
                sys.exit(f"{current.name} needs {name}, which was not found")
    return sorted((p for p in found.values() if p), key=lambda p: p.name.lower())


def hardware(out):
    from PIL import Image
    import pillow_heif
    pillow_heif.register_heif_opener()
    source = IOS / "Console/Hardware"
    wanted = dict(reversed(l.split(None, 1)) for l in (IOS / "Console/Hardware.sha256").read_text().splitlines() if l.strip())
    done = 0
    for path in sorted((source / "deck").rglob("*")):
        if not path.is_file(): continue
        name = path.relative_to(source).as_posix()
        data = path.read_bytes()
        if path.suffix == ".json": data = data.replace(b"\r\n", b"\n")  # git may have converted the text
        if hashlib.sha256(data).hexdigest() != wanted.get(name):
            sys.exit(f"{name} differs from Hardware.sha256")
        target = out / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if path.suffix == ".heic":
            target = target.with_suffix(".png")
            if target.exists() and target.stat().st_mtime > path.stat().st_mtime: continue
            image = Image.open(path)
            # Without a colour profile the photographs are sRGB, as PNG assumes.
            image.save(target, compress_level=6)
        else:
            shutil.copy2(path, target)
        done += 1
    return done


README = """superdream for Windows
======================

Start superdream.exe and choose a cartridge image that you own. Pokemon Emerald (English) is played with 3D graphics,
which the program downloads once (about 620 MB) and verifies. Every other Game Boy, Game Boy Color or
Game Boy Advance game opens in superdream-classic.exe. This folder contains no games.

Needs 64-bit Windows 10 or 11 and, for the 3D graphics, a graphics card with a Vulkan 1.3 driver.

Move       arrows, WASD, D-pad or stick
A / B      X / Z             L / R      Q / E
Start      Enter             Select     Backspace or right Shift
F1         original / 3D picture (in the classic player: all keys)
F11        full screen       F12        screenshot
Esc        pause             Ctrl+O     open another game

Saves, settings and graphics are in %LOCALAPPDATA%\\SuperdreamPort. Dated copies of each save are in its
SaveBackups folder. Deleting the program does not delete them.

Licences and notices are in the folder "notices". The Emerald enhancement and its graphics may only be used and shared
noncommercially.
"""


WINDOWS_NOTICES = """# Windows port third-party notices

In addition to the components listed in THIRD_PARTY_NOTICES.md and DEPENDENCY_NOTICES.md
(mGBA 0.10.5 under MPL 2.0, inih under BSD-3-Clause, blip_buf 1.1.0 under LGPL 2.1+,
MurmurHash3 and CRC routines, and Draco 1.5.9 under Apache 2.0), the Windows port bundles:

- **SDL3 3.4.22** — zlib License (`SDL3-LICENSE.txt`). Windowing, input and audio output.
- **Brotli 1.2.0** — MIT License (`Compression-LICENSE-brotli`). Compact asset decompression.
- **LZFSE 1.0** — BSD-3-Clause License (`Compression-LICENSE-lzfse`). Compact pack decompression.
- **zlib 1.3.1** — zlib License (`zlib-LICENSE`). Deflate compression and decompression.
- **Ed25519 verification** — field and group arithmetic follow TweetNaCl 20140427 (public domain;
  Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter Schwabe, Sjaak Smetsers).
- **Swift runtime and Foundation** — Apache License 2.0 with Runtime Library Exception
  (`Swift-LICENSE.txt` or `Swift-NOTICE.txt`).
- **Microsoft Visual C++ Redistributable** — Microsoft Software License Terms (redistributed runtime DLLs).
"""


def notices(out):
    out.mkdir(parents=True, exist_ok=True)
    for name in ("LICENSE", "LICENSING.md", "TRADEMARKS.md", "THIRD_PARTY_NOTICES.md", "DEPENDENCY_NOTICES.md"):
        shutil.copy2(REPO / name, out)
    for folder in ("LICENSES", "notices"):
        if (REPO / folder).is_dir():
            for f in (REPO / folder).iterdir():
                if f.is_file(): shutil.copy2(f, out)
    shutil.copy2(IOS / "Packages/Emerald/LICENSE", out / "Emerald-LICENSE")
    for f in build.SHIMS.glob("*/LICENSE*"): shutil.copy2(f, out / f"{f.parent.name}-{f.name}")
    bundled = [
        ("Compression-LICENSE-brotli", [LOCAL / "brotli/LICENSE", REPO / "notices/brotli-MIT.txt", REPO / "notices/LICENSE-brotli", build.SHIMS / "Compression/LICENSE-brotli"]),
        ("Compression-LICENSE-lzfse", [LOCAL / "lzfse/LICENSE", REPO / "notices/lzfse-BSD-3-Clause.txt", REPO / "notices/LICENSE-lzfse", build.SHIMS / "Compression/LICENSE-lzfse"]),
        ("zlib-LICENSE", [LOCAL / "zlib/LICENSE", REPO / "notices/zlib-Zlib.txt", REPO / "notices/LICENSE-zlib", build.SHIMS / "zlib/LICENSE"]),
        ("SDL3-LICENSE.txt", [LOCAL / "sdl/SDL3-3.4.22/LICENSE.txt", LOCAL / "sdl/SDL3-3.4.22/LICENSE", REPO / "notices/sdl3-Zlib.txt", REPO / "notices/SDL3-LICENSE.txt"]),
    ]
    for dest_name, candidates in bundled:
        found = next((p for p in candidates if p.is_file()), None)
        if not found: sys.exit(f"Required third-party license missing for {dest_name} (run windows/setup.py)")
        shutil.copy2(found, out / dest_name)
    swift = [p for p in (pathlib.Path(next(f for f in map(str, runtime_folders()) if "Runtimes" in f)).parents[3]).rglob("LICENSE*.txt") if "swift" in str(p).lower()]
    if swift: shutil.copy2(swift[0], out / "Swift-LICENSE.txt")
    else: (out / "Swift-NOTICE.txt").write_text("The Swift runtime and Foundation are Copyright Apple Inc. and the Swift project authors,\nlicensed under the Apache License 2.0 with Runtime Library Exception. See https://swift.org/LICENSE.txt\n")
    (out / "WINDOWS_THIRD_PARTY_NOTICES.md").write_text(WINDOWS_NOTICES, encoding="utf-8", newline="\n")


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--out", type=pathlib.Path, default=LOCAL / "dist/superdream")
    a.add_argument("--bin", type=pathlib.Path, default=build.OUT / "bin")
    a.add_argument("--shaders", type=pathlib.Path, default=pathlib.Path(os.environ.get("SD_SHADERS", LOCAL / "shaders")))
    a.add_argument("--hardware", type=pathlib.Path); a.add_argument("--zip", action="store_true")
    a.add_argument("--classic-only", action="store_true", help="only the player that needs neither shaders nor Swift")
    o = a.parse_args()
    if o.hardware:
        print(f"{hardware(o.hardware)} files written to {o.hardware}")
        return
    names = ["superdream-classic.exe"] + ([] if o.classic_only else ["superdream.exe"])
    programs = [o.bin / n for n in names]
    for p in programs:
        if not p.exists(): sys.exit(f"{p} is missing. Run windows/build.py Classic Host first.")
    if o.out.exists():
        # Only ever replace a folder that this script made.
        if any(o.out.iterdir()) and not (o.out / "superdream-classic.exe").exists(): sys.exit(f"{o.out} is not a bundle, refusing to replace it")
        shutil.rmtree(o.out)
    o.out.mkdir(parents=True)
    for f in [*programs, *libraries(programs, [o.bin, *runtime_folders()])]: shutil.copy2(f, o.out)
    if not o.classic_only:
        index = o.shaders / "shaders.json"
        if not index.exists(): sys.exit(f"{index} is missing. Run windows/shaders/build.py first.")
        shutil.copytree(o.shaders, o.out / "shaders", ignore=lambda d, n: [x for x in n if not x.endswith((".spv", ".json"))])
        hardware(o.out / "Hardware")
    notices(o.out / "notices")
    (o.out / "README.txt").write_text(README, encoding="utf-8", newline="\r\n")
    files = [f for f in o.out.rglob("*") if f.is_file()]
    bad = [f for f in files if f.suffix.lower() in FORBIDDEN]
    if bad: sys.exit(f"Refusing to bundle {bad[0]}")
    print(f"{o.out}: {len(files)} files, {sum(f.stat().st_size for f in files) / 1e6:.0f} MB")
    if o.zip: print(shutil.make_archive(str(o.out), "zip", o.out.parent, o.out.name))


if __name__ == "__main__":
    main()
