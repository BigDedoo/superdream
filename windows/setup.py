"""Fetch and build Windows port dependencies into .local/windows (override with SD_LOCAL).

Usage:
  python windows/setup.py [--cache DIR] [--skip-mgba] [--force]

Downloads, verifies SHA-256 checksums, and unpacks:
  - mGBA 0.10.5 (and builds static mgba.lib)
  - SDL3 3.4.22 (VC development package)
  - Slang 2026.24.2 (compositor shader compiler)
  - Vulkan SDK 1.4.370.0 (copy-only extract unless VULKAN_SDK is already set)
  - Brotli 1.2.0, LZFSE 1.0, and zlib 1.3.1 (sources for Compression and zlib shims)
  - CMake 4.5.2 (only if cmake is not already available on PATH or in Visual Studio)

Also locates Visual Studio C++ Build Tools (via vswhere.exe) and Swift for Windows,
writing .local/windows/env.cmd for windows/build.py.
"""
import argparse, hashlib, os, pathlib, re, shutil, subprocess, sys, tarfile, tempfile, urllib.request, zipfile

REPO = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_LOCAL = pathlib.Path(os.environ.get("SD_LOCAL", REPO / ".local/windows"))

DEPS = {
    "mgba": {
        "version": "0.10.5",
        "url": "https://codeload.github.com/mgba-emu/mgba/tar.gz/refs/tags/0.10.5",
        "file": "mgba-0.10.5.tgz",
        "aliases": ("core.tgz",),
        "sha256": "91d6fbd32abcbdf030d58d3f562de25ebbc9d56040d513ff8e5c19bee9dacf14",
    },
    "sdl": {
        "version": "3.4.22",
        "url": "https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-devel-3.4.22-VC.zip",
        "file": "SDL3-devel-3.4.22-VC.zip",
        "aliases": ("sdl.zip",),
        "sha256": "8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b",
    },
    "slang": {
        "version": "2026.24.2",
        "url": "https://github.com/shader-slang/slang/releases/download/v2026.24.2/slang-2026.24.2-windows-x86_64.zip",
        "file": "slang-2026.24.2-windows-x86_64.zip",
        "aliases": ("slang.zip",),
        "sha256": "fb138ece3d9d67ecd34006a19cd08e60e089e3bbe2fab6949f6ae7f09bada757",
    },
    "vulkan": {
        "version": "1.4.370.0",
        "url": "https://sdk.lunarg.com/sdk/download/1.4.370.0/windows/vulkansdk-windows-X64-1.4.370.0.exe",
        "file": "vulkansdk-windows-X64-1.4.370.0.exe",
        "aliases": ("vulkansdk.exe",),
        "sha256": "05b984f7279c82b5e4cee9db326ade1f759230fa07a37f5f1f486f158f3a4102",
    },
    "brotli": {
        "version": "1.2.0",
        "url": "https://codeload.github.com/google/brotli/tar.gz/refs/tags/v1.2.0",
        "file": "brotli-1.2.0.tgz",
        "aliases": (),
        "sha256": "816c96e8e8f193b40151dad7e8ff37b1221d019dbcb9c35cd3fadbfe6477dfec",
    },
    "lzfse": {
        "version": "1.0",
        "url": "https://codeload.github.com/lzfse/lzfse/tar.gz/refs/tags/lzfse-1.0",
        "file": "lzfse-1.0.tgz",
        "aliases": (),
        "sha256": "cf85f373f09e9177c0b21dbfbb427efaedc02d035d2aade65eb58a3cbf9ad267",
    },
    "zlib": {
        "version": "1.3.1",
        "url": "https://codeload.github.com/madler/zlib/tar.gz/refs/tags/v1.3.1",
        "file": "zlib-1.3.1.tgz",
        "aliases": (),
        "sha256": "17e88863f3600672ab49182f217281b6fc4d3c762bde361935e436a95214d05c",
    },
    "cmake": {
        "version": "4.5.2",
        "url": "https://github.com/Kitware/CMake/releases/download/v4.5.2/cmake-4.5.2-windows-x86_64.zip",
        "file": "cmake-4.5.2-windows-x86_64.zip",
        "aliases": ("cmake.zip",),
        "sha256": "146cb18047db605762c0ac1297fc52236d6d03ac0b866a40bbd680534d96d01d",
    },
}

ZLIB_SOURCES = {
    "adler32.c", "compress.c", "crc32.c", "crc32.h", "deflate.c", "deflate.h",
    "gzguts.h", "inffast.c", "inffast.h", "inffixed.h", "inflate.c", "inflate.h",
    "inftrees.c", "inftrees.h", "trees.c", "trees.h", "uncompr.c", "zutil.c", "zutil.h",
}

ZLIB_MODULEMAP = """module zlib {
  header "zlib.h"
  export *
}
"""


def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify(path, expected, label):
    actual = sha256(path)
    if actual != expected:
        sys.exit(f"{label} SHA-256 mismatch for {path}:\n  expected {expected}\n  got      {actual}")


def fetch(name, downloads, cache):
    spec = DEPS[name]
    expected = spec["sha256"]
    candidates = [spec["file"], *spec["aliases"]]
    if cache:
        for fname in candidates:
            p = cache / fname
            if p.is_file():
                verify(p, expected, name)
                print(f"[ok] {name} {spec['version']} (cached {p.name}, SHA-256 verified)", flush=True)
                return p
    downloads.mkdir(parents=True, exist_ok=True)
    target = downloads / spec["file"]
    if target.is_file():
        verify(target, expected, name)
        print(f"[ok] {name} {spec['version']} (downloaded {target.name}, SHA-256 verified)", flush=True)
        return target
    print(f"[fetch] {name} {spec['version']} <- {spec['url']}", flush=True)
    part = target.with_suffix(target.suffix + ".part")
    req = urllib.request.Request(spec["url"], headers={"User-Agent": "superdream-windows-setup"})
    with urllib.request.urlopen(req, timeout=180) as resp, part.open("wb") as out:
        shutil.copyfileobj(resp, out, length=1 << 20)
    verify(part, expected, name)
    part.replace(target)
    print(f"[ok] {name} {spec['version']} (SHA-256 verified)", flush=True)
    return target


def safe_parts(rel):
    p = pathlib.PurePosixPath(rel.replace("\\", "/"))
    if p.is_absolute() or ".." in p.parts:
        sys.exit(f"Unsafe archive entry path: {rel}")
    return p


def extract_zip(archive, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp(dir=dest.parent, prefix=f".{dest.name}."))
    try:
        with zipfile.ZipFile(archive) as z:
            for info in z.infolist():
                p = safe_parts(info.filename)
                if not p.parts:
                    continue
                target = work.joinpath(*p.parts)
                if info.is_dir():
                    target.mkdir(parents=True, exist_ok=True)
                else:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with z.open(info) as src, target.open("wb") as dst:
                        shutil.copyfileobj(src, dst)
        shutil.rmtree(dest, ignore_errors=True)
        work.replace(dest)
    except Exception:
        shutil.rmtree(work, ignore_errors=True)
        raise


def extract_tar(archive, dest, strip=0, select=None):
    dest.parent.mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp(dir=dest.parent, prefix=f".{dest.name}."))
    try:
        with tarfile.open(archive, "r:*") as t:
            for m in t.getmembers():
                if not m.isfile():
                    continue
                p = safe_parts(m.name)
                if len(p.parts) <= strip:
                    continue
                rel = pathlib.PurePosixPath(*p.parts[strip:])
                out_rel = select(rel) if select else rel
                if out_rel is None:
                    continue
                target = work.joinpath(*pathlib.PurePosixPath(out_rel).parts)
                target.parent.mkdir(parents=True, exist_ok=True)
                with t.extractfile(m) as src, target.open("wb") as dst:
                    shutil.copyfileobj(src, dst)
        shutil.rmtree(dest, ignore_errors=True)
        work.replace(dest)
    except Exception:
        shutil.rmtree(work, ignore_errors=True)
        raise


def version_key(path):
    return [int(x) if x.isdigit() else x.lower() for x in re.split(r"(\d+)", path.name)]


def find_vs():
    env_vs = os.environ.get("VSINSTALLDIR")
    if env_vs:
        vc = pathlib.Path(env_vs) / "VC/Auxiliary/Build/vcvars64.bat"
        if vc.is_file():
            return pathlib.Path(env_vs), vc
    pf86 = os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")
    vswhere = pathlib.Path(pf86) / "Microsoft Visual Studio/Installer/vswhere.exe"
    if vswhere.is_file():
        p = subprocess.run(
            [
                str(vswhere), "-latest", "-prerelease", "-products", "*",
                "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
                "-property", "installationPath",
            ],
            capture_output=True, text=True, errors="replace",
        )
        install = p.stdout.strip().splitlines()[0] if p.stdout.strip() else ""
        if install:
            root = pathlib.Path(install)
            vc = root / "VC/Auxiliary/Build/vcvars64.bat"
            if vc.is_file():
                return root, vc
    sys.exit(
        "Visual Studio C++ Build Tools (x64) not found.\n"
        "Install Visual Studio 2022+ or Build Tools for Visual Studio with the\n"
        "'Desktop development with C++' workload (Microsoft.VisualStudio.Component.VC.Tools.x86.x64)."
    )


def find_swift():
    roots = []
    if os.environ.get("SWIFT_HOME"):
        roots.append(pathlib.Path(os.environ["SWIFT_HOME"]))
    local_app = os.environ.get("LOCALAPPDATA")
    if local_app:
        roots.append(pathlib.Path(local_app) / "Programs/Swift")
    roots.append(pathlib.Path(r"C:\Library\Developer"))
    for root in roots:
        if not root.is_dir():
            continue
        toolchains = sorted(
            (p for p in (root / "Toolchains").glob("*") if (p / "usr/bin/swiftc.exe").is_file()),
            key=version_key, reverse=True,
        ) if (root / "Toolchains").is_dir() else []
        runtimes = sorted(
            (p for p in (root / "Runtimes").glob("*") if (p / "usr/bin").is_dir()),
            key=version_key, reverse=True,
        ) if (root / "Runtimes").is_dir() else []
        sdks = sorted(
            (p for p in (root / "Platforms").glob("*/Windows.platform/Developer/SDKs/Windows.sdk") if p.is_dir()),
            key=lambda p: version_key(p.parents[3]), reverse=True,
        ) if (root / "Platforms").is_dir() else []
        if toolchains and runtimes and sdks:
            return toolchains[0] / "usr/bin", runtimes[0] / "usr/bin", sdks[0]
    sys.exit(
        "Swift 6.x Windows toolchain not found.\n"
        "Install Swift for Windows from https://www.swift.org/install/windows/\n"
        "(expected under %LOCALAPPDATA%\\Programs\\Swift, or set SWIFT_HOME)."
    )


def find_cmake_and_ninja(vs_root, local, downloads, cache, force):
    vs_cmake_root = vs_root / "Common7/IDE/CommonExtensions/Microsoft/CMake"
    cmake_exe = shutil.which("cmake")
    if not cmake_exe:
        bundled = vs_cmake_root / "CMake/bin/cmake.exe"
        if bundled.is_file():
            cmake_exe = str(bundled)
    if not cmake_exe:
        local_cmake = local / "cmake/cmake-4.5.2-windows-x86_64/bin/cmake.exe"
        if force or not local_cmake.is_file():
            archive = fetch("cmake", downloads, cache)
            extract_zip(archive, local / "cmake")
        if not local_cmake.is_file():
            sys.exit(f"Extracted CMake is missing {local_cmake}")
        cmake_exe = str(local_cmake)
    ninja_exe = shutil.which("ninja")
    if not ninja_exe:
        bundled_ninja = vs_cmake_root / "Ninja/ninja.exe"
        if bundled_ninja.is_file():
            ninja_exe = str(bundled_ninja)
    return pathlib.Path(cmake_exe), (pathlib.Path(ninja_exe) if ninja_exe else None)


def is_valid_vulkan_sdk(path):
    return (
        (path / "Include/vulkan/vulkan.h").is_file()
        and (path / "Bin/glslangValidator.exe").is_file()
        and (path / "Bin/spirv-opt.exe").is_file()
        and (path / "Bin/spirv-val.exe").is_file()
    )


def setup_vulkan(local, downloads, cache, force):
    env_vk = os.environ.get("VULKAN_SDK")
    if env_vk and not force:
        candidate = pathlib.Path(env_vk)
        if is_valid_vulkan_sdk(candidate):
            print(f"[ok] vulkan (reusing VULKAN_SDK={candidate})", flush=True)
            return candidate
    dest = local / "vulkan"
    if not force and is_valid_vulkan_sdk(dest):
        print(f"[ok] vulkan {DEPS['vulkan']['version']} (already installed in {dest})", flush=True)
        return dest
    installer = fetch("vulkan", downloads, cache)
    if dest.exists():
        shutil.rmtree(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    print(f"[extract] vulkan {DEPS['vulkan']['version']} -> {dest} (copy-only, no admin required)", flush=True)
    p = subprocess.run(
        [
            str(installer), "--root", str(dest),
            "--accept-licenses", "--default-answer", "--confirm-command",
            "install", "copy_only=1",
        ],
        capture_output=True, text=True, errors="replace",
    )
    if p.returncode or not is_valid_vulkan_sdk(dest):
        sys.exit(f"Vulkan SDK copy-only extraction failed (exit {p.returncode}):\n{p.stdout}\n{p.stderr}")
    print(f"[ok] vulkan {DEPS['vulkan']['version']} extracted", flush=True)
    return dest


def setup_zlib(local, downloads, cache, force):
    dest = local / "zlib"
    patched_h = dest / "include/zlib.h"
    if not force and patched_h.is_file() and (dest / "include/module.modulemap").is_file() and (dest / "src/crc32.c").is_file():
        print(f"[ok] zlib {DEPS['zlib']['version']} (already prepared)", flush=True)
        return
    archive = fetch("zlib", downloads, cache)

    def pick(rel):
        name = rel.as_posix()
        if "/" in name:
            return None
        if name == "LICENSE":
            return "LICENSE"
        if name in ("zlib.h", "zconf.h"):
            return f"include/{name}"
        if name in ZLIB_SOURCES:
            return f"src/{name}"
        return None

    extract_tar(archive, dest, strip=1, select=pick)
    # Rename crc32's linker symbol so it does not collide with mGBA's crc32.
    old = "ZEXTERN uLong ZEXPORT crc32(uLong crc, const Bytef *buf, uInt len);"
    new = (
        "// Altered for this port: mGBA exports another function of this name, so the linker sees a different one.\n"
        "// __asm__ only changes the symbol.\n"
        'ZEXTERN uLong ZEXPORT crc32(uLong crc, const Bytef *buf, uInt len) __asm__("sd_zlib_crc32");'
    )
    text = patched_h.read_text(encoding="utf-8")
    if text.count(old) != 1:
        sys.exit("Unexpected zlib.h while applying sd_zlib_crc32 symbol patch")
    patched_h.write_text(text.replace(old, new, 1), encoding="utf-8", newline="\n")
    (dest / "include/module.modulemap").write_text(ZLIB_MODULEMAP, encoding="utf-8", newline="\n")
    print(f"[ok] zlib {DEPS['zlib']['version']} unpacked and patched", flush=True)


def write_env_cmd(local, vcvars, swift_tc, swift_rt, swift_sdk, cmake_exe, ninja_exe, slang_bin, vulkan_dir):
    path_entries = [str(swift_tc), str(swift_rt), str(cmake_exe.parent)]
    if ninja_exe and str(ninja_exe.parent) not in path_entries:
        path_entries.append(str(ninja_exe.parent))
    path_entries.extend([str(slang_bin), str(vulkan_dir / "Bin")])
    lines = [
        "@echo off",
        f'call "{vcvars}" >nul',
        f'set "PATH={";".join(path_entries)};%PATH%"',
        f'set "SDKROOT={swift_sdk}"',
        f'set "VULKAN_SDK={vulkan_dir}"',
        "%*",
        "",
    ]
    env_cmd = local / "env.cmd"
    env_cmd.write_text("\r\n".join(lines), encoding="utf-8")
    # Invalidate cached env.json in default build dir if present.
    cached = local / "build/env.json"
    if cached.exists():
        cached.unlink()
    print(f"[ok] wrote {env_cmd}", flush=True)
    return env_cmd


def capture_env(env_cmd):
    p = subprocess.run(f'"{env_cmd}" set', shell=True, capture_output=True, text=True, errors="replace")
    if p.returncode:
        sys.exit(f"Failed to capture toolchain environment from {env_cmd}:\n{p.stdout}\n{p.stderr}")
    return dict(l.split("=", 1) for l in p.stdout.splitlines() if "=" in l)


def build_mgba(local, env, cmake_exe, ninja_exe, force):
    src = local / f"mgba/mgba-{DEPS['mgba']['version']}"
    out = local / "mgba-build"
    lib = out / "mgba.lib"
    flags_h = out / "include/mgba/flags.h"
    if not force and lib.is_file() and flags_h.is_file():
        print(f"[ok] mgba {DEPS['mgba']['version']} (already built: {lib})", flush=True)
        return
    if force and out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True, exist_ok=True)
    gen = ["-G", "Ninja"] if ninja_exe else ["-A", "x64"]
    cfg = [
        str(cmake_exe), "-S", str(src), "-B", str(out), *gen,
        "-DCMAKE_C_COMPILER=cl",
        "-DCMAKE_CXX_COMPILER=cl",
        "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
        "-DLIBMGBA_ONLY=ON",
        "-DBUILD_STATIC=ON",
        "-DBUILD_SHARED=OFF",
        "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL",
        "-DUSE_ZLIB=OFF",
        "-DUSE_PNG=OFF",
        "-DUSE_LIBZIP=OFF",
        "-DUSE_MINIZIP=OFF",
        "-DUSE_LZMA=OFF",
        "-DUSE_SQLITE3=OFF",
        "-DUSE_FFMPEG=OFF",
        "-DUSE_ELF=OFF",
        "-DUSE_LUA=OFF",
        "-DUSE_EDITLINE=OFF",
        "-DUSE_GDB_STUB=OFF",
        "-DUSE_DEBUGGERS=OFF",
        "-DENABLE_SCRIPTING=OFF",
    ]
    print(f"[build] configuring mGBA {DEPS['mgba']['version']} ({'Ninja' if ninja_exe else 'Visual Studio'})...", flush=True)
    p = subprocess.run(cfg, env=env, capture_output=True, text=True, errors="replace")
    if p.returncode:
        sys.exit(f"mGBA CMake configure failed:\n{p.stdout}\n{p.stderr}")
    print(f"[build] compiling static mgba.lib...", flush=True)
    p = subprocess.run([str(cmake_exe), "--build", str(out), "--config", "Release", "--target", "mgba", "--parallel"],
                       env=env, capture_output=True, text=True, errors="replace")
    if p.returncode:
        sys.exit(f"mGBA build failed:\n{p.stdout}\n{p.stderr}")
    if not lib.is_file() and (out / "Release/mgba.lib").is_file():
        shutil.copy2(out / "Release/mgba.lib", lib)
    if not lib.is_file() or not flags_h.is_file():
        sys.exit(f"mGBA build did not produce expected outputs ({lib}, {flags_h})")
    print(f"[ok] mgba {DEPS['mgba']['version']} built -> {lib}", flush=True)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--local", type=pathlib.Path, default=DEFAULT_LOCAL, help="target directory (default: .local/windows)")
    a.add_argument("--cache", type=pathlib.Path, help="optional local directory of pre-downloaded archives (still SHA-256 verified)")
    a.add_argument("--skip-mgba", action="store_true", help="skip building mgba.lib")
    a.add_argument("--force", action="store_true", help="re-extract and rebuild existing dependencies")
    o = a.parse_args()

    local = o.local.resolve()
    downloads = local / "downloads"
    cache = o.cache.resolve() if o.cache else None
    local.mkdir(parents=True, exist_ok=True)

    vs_root, vcvars = find_vs()
    swift_tc, swift_rt, swift_sdk = find_swift()
    cmake_exe, ninja_exe = find_cmake_and_ninja(vs_root, local, downloads, cache, o.force)
    print(f"[ok] Visual Studio: {vs_root}")
    print(f"[ok] Swift: {swift_tc.parents[1].name} (SDK: {swift_sdk.parents[2].name})")
    print(f"[ok] CMake: {cmake_exe}" + (f", Ninja: {ninja_exe}" if ninja_exe else " (no Ninja; using VS generator)"))

    # mGBA source
    mgba_dir = local / "mgba"
    mgba_src = mgba_dir / f"mgba-{DEPS['mgba']['version']}"
    if o.force or not (mgba_src / "CMakeLists.txt").is_file():
        extract_tar(fetch("mgba", downloads, cache), mgba_dir, strip=0)
    else:
        print(f"[ok] mgba {DEPS['mgba']['version']} source already extracted")

    # SDL3
    sdl_dir = local / "sdl"
    if o.force or not (sdl_dir / f"SDL3-{DEPS['sdl']['version']}/lib/x64/SDL3.lib").is_file():
        extract_zip(fetch("sdl", downloads, cache), sdl_dir)
    else:
        print(f"[ok] sdl {DEPS['sdl']['version']} already extracted")

    # Slang
    slang_dir = local / "slang"
    if o.force or not (slang_dir / "bin/slangc.exe").is_file():
        extract_zip(fetch("slang", downloads, cache), slang_dir)
    else:
        print(f"[ok] slang {DEPS['slang']['version']} already extracted")

    # Vulkan SDK
    vulkan_dir = setup_vulkan(local, downloads, cache, o.force)

    # Brotli 1.2.0
    brotli_dir = local / "brotli"
    if o.force or not (brotli_dir / "c/include/brotli/decode.h").is_file():
        extract_tar(fetch("brotli", downloads, cache), brotli_dir, strip=1,
                    select=lambda r: r if r.parts[0] == "c" or r.as_posix() == "LICENSE" else None)
    else:
        print(f"[ok] brotli {DEPS['brotli']['version']} already extracted")

    # LZFSE 1.0
    lzfse_dir = local / "lzfse"
    if o.force or not (lzfse_dir / "src/lzfse.h").is_file():
        extract_tar(fetch("lzfse", downloads, cache), lzfse_dir, strip=1,
                    select=lambda r: r if r.parts[0] == "src" or r.as_posix() == "LICENSE" else None)
    else:
        print(f"[ok] lzfse {DEPS['lzfse']['version']} already extracted")

    # zlib 1.3.1 (patched)
    setup_zlib(local, downloads, cache, o.force)

    # Generate env.cmd
    env_cmd = write_env_cmd(local, vcvars, swift_tc, swift_rt, swift_sdk, cmake_exe, ninja_exe, slang_dir / "bin", vulkan_dir)

    # Build static mgba.lib
    if not o.skip_mgba:
        env = capture_env(env_cmd)
        build_mgba(local, env, cmake_exe, ninja_exe, o.force)

    print("\nWindows setup complete. Next steps:")
    print("  python windows/build.py Classic Host -j 8")
    print("  python windows/shaders/build.py")
    print("  python windows/package.py --zip")


if __name__ == "__main__":
    main()
