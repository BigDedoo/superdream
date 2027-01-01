"""Build superdream-classic for Windows into .local/windows (or SD_LOCAL).

  python windows/setup.py            fetch mGBA and SDL3, then build the player
  python windows/setup.py sample     build the Sunseed and battery test cartridges
  python windows/setup.py check      build both, then run the checks without a window

Needs Python 3.10+ and Visual Studio or its Build Tools with "Desktop development
with C++", including "C++ CMake tools" and "C++ Clang tools for Windows".
"""
import argparse, hashlib, importlib.util, os, pathlib, shutil, struct, subprocess, sys, tarfile, tempfile, urllib.request, zipfile
from concurrent.futures import ThreadPoolExecutor

REPO = pathlib.Path(__file__).resolve().parents[1]
LOCAL = pathlib.Path(os.environ.get("SD_LOCAL", REPO / ".local/windows")).resolve()
HOST = REPO / "windows/host"
OUT, OBJ, ROMS = LOCAL / "classic", LOCAL / "obj", LOCAL / "sample"
# The mGBA archive and digest are those of ios/Tools/mgba.sh.
ARCHIVES = {
    "mgba-0.10.5": ("mgba-0.10.5.tgz", "https://codeload.github.com/mgba-emu/mgba/tar.gz/refs/tags/0.10.5",
                    "91d6fbd32abcbdf030d58d3f562de25ebbc9d56040d513ff8e5c19bee9dacf14"),
    "SDL3-3.4.22": ("SDL3-devel-3.4.22-VC.zip", "https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-devel-3.4.22-VC.zip",
                    "8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b"),
}
MGBA, SDL = (LOCAL / name for name in ARCHIVES)
MGBA_BUILD = LOCAL / "mgba-build"
MGBA_OFF = ["BUILD_SHARED", "USE_ZLIB", "USE_PNG", "USE_LIBZIP", "USE_MINIZIP", "USE_LZMA", "USE_SQLITE3", "USE_FFMPEG", "USE_ELF",
            "USE_LUA", "USE_EDITLINE", "USE_GDB_STUB", "USE_DEBUGGERS", "ENABLE_SCRIPTING"]


def run(command, env=None):
    p = subprocess.run([str(c) for c in command], env=env, capture_output=True, text=True, errors="replace")
    if p.returncode:
        sys.exit(f"Failed: {subprocess.list2cmdline(str(c) for c in command)}\n{p.stdout}{p.stderr}")
    return p.stdout


def visual_studio():
    vswhere = pathlib.Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Microsoft Visual Studio/Installer/vswhere.exe"
    found = run([vswhere, "-latest", "-prerelease", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
                 "-property", "installationPath"]).split("\n")[0].strip() if vswhere.is_file() else ""
    if not found:
        sys.exit('Install the Visual Studio Build Tools with "Desktop development with C++".')
    return pathlib.Path(found)


class Tools:
    """Visual Studio's own environment, and the programs this build runs in it."""
    def __init__(self):
        root = visual_studio()
        text = subprocess.run(f'"{root / "VC/Auxiliary/Build/vcvars64.bat"}" >nul && set', shell=True, capture_output=True, text=True, errors="replace").stdout
        self.env = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
        cmake = root / "Common7/IDE/CommonExtensions/Microsoft/CMake"
        self.clang = self.find("clang", root / "VC/Tools/Llvm/x64/bin", "C++ Clang tools for Windows")
        self.cmake = self.find("cmake", cmake / "CMake/bin", "C++ CMake tools for Windows")
        self.ninja = self.find("ninja", cmake / "Ninja", "C++ CMake tools for Windows")
        self.link = self.find("link", None, "MSVC x64 build tools")

    def find(self, name, folder, component):
        path = next(v for k, v in self.env.items() if k.upper() == "PATH")
        found = folder and shutil.which(name, path=str(folder)) or shutil.which(name, path=path)
        if not found:
            sys.exit(f'{name} was not found. Add "{component}" in the Visual Studio Installer.')
        return found


def fetch(name):
    """Unpack a pinned archive once, after checking its digest."""
    target = LOCAL / name
    if target.is_dir():
        return
    file, url, digest = ARCHIVES[name]
    archive = LOCAL / "downloads" / file
    archive.parent.mkdir(parents=True, exist_ok=True)
    if not archive.is_file():
        print(f"Downloading {url}", flush=True)
        part = archive.with_name(file + ".part")
        with urllib.request.urlopen(url, timeout=180) as source, part.open("wb") as out:
            shutil.copyfileobj(source, out)
        part.replace(archive)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        sys.exit(f"{archive} does not have the expected SHA-256. Delete it and try again.")
    with tempfile.TemporaryDirectory(dir=LOCAL) as work:
        if file.endswith(".zip"):
            with zipfile.ZipFile(archive) as z: z.extractall(work)
        else:
            with tarfile.open(archive) as t: t.extractall(work, filter="data")
        (pathlib.Path(work) / name).replace(target)


def build_mgba(tools):
    if (MGBA_BUILD / "mgba.lib").is_file():
        return
    print("Building mGBA 0.10.5", flush=True)
    run([tools.cmake, "-S", MGBA, "-B", MGBA_BUILD, "-G", "Ninja", f"-DCMAKE_MAKE_PROGRAM={tools.ninja}", "-DCMAKE_C_COMPILER=cl", "-DCMAKE_CXX_COMPILER=cl",
         "-DCMAKE_POLICY_VERSION_MINIMUM=3.5", "-DCMAKE_BUILD_TYPE=Release", "-DLIBMGBA_ONLY=ON", "-DBUILD_STATIC=ON", *(f"-D{name}=OFF" for name in MGBA_OFF)], tools.env)
    run([tools.cmake, "--build", MGBA_BUILD, "--target", "mgba"], tools.env)


def build_player(tools):
    for folder in (OUT, OBJ): folder.mkdir(parents=True, exist_ok=True)
    includes = [REPO / "ios/Platform/Core", SDL / "include", MGBA / "include", MGBA_BUILD / "include"]
    defines = ["_DLL", "_MT", "_CRT_SECURE_NO_WARNINGS", "_USE_MATH_DEFINES", "NOMINMAX", "UNICODE", "_UNICODE", "WIN32_LEAN_AND_MEAN",
               "BUILD_STATIC", "HAVE_SETLOCALE", "HAVE_STRDUP", "M_CORE_GB", "M_CORE_GBA"]
    def compile_c(source):
        target = OBJ / (source.stem + ".obj")
        run([tools.clang, "--target=x86_64-pc-windows-msvc", "-c", "-std=gnu17", "-O2", "-Xclang", "--dependent-lib=msvcrt", *(f"-D{d}" for d in defines),
             *(x for i in includes for x in ("-I", i)), source, "-o", target], tools.env)
        return target
    with ThreadPoolExecutor() as pool:
        objects = list(pool.map(compile_c, sorted((HOST / "classic").glob("*.c"))))
    system = ["ws2_32", "shlwapi", "shell32", "ole32", "uuid", "user32", "gdi32", "bcrypt", "advapi32"]
    run([tools.link, "/nologo", "/MACHINE:X64", "/SUBSYSTEM:WINDOWS", "/OPT:REF", f"/OUT:{OUT / 'superdream-classic.exe'}", *objects,
         MGBA_BUILD / "mgba.lib", SDL / "lib/x64/SDL3.lib", *(f"{s}.lib" for s in system)], tools.env)
    shutil.copy2(SDL / "lib/x64/SDL3.dll", OUT)
    print(f"Built {OUT / 'superdream-classic.exe'}", flush=True)


def sunseed(tools):
    """Sunseed Grove from ios/Packages/Grove/fixture.py, with this clang in place of xcrun's."""
    spec = importlib.util.spec_from_file_location("grove_fixture", REPO / "ios/Packages/Grove/fixture.py")
    fixture = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fixture)
    class Assembler:
        @staticmethod
        def run(command, **options):
            return subprocess.run([tools.clang, *map(str, command[2:])] if command[:2] == ["xcrun", "clang"] else command, **options)
    fixture.subprocess = Assembler
    return fixture.cartridge()


def battery(tools):
    """tests/battery.s, which saves in the game. Sunseed keeps no battery save."""
    with tempfile.TemporaryDirectory() as tmp:
        obj = pathlib.Path(tmp) / "battery.o"
        run([tools.clang, "-target", "armv4t-none-eabi", "-c", HOST / "tests/battery.s", "-o", obj])
        elf = obj.read_bytes()
    sections, = struct.unpack_from("<I", elf, 32)
    stride, count, strings = struct.unpack_from("<HHH", elf, 46)
    table = [struct.unpack_from("<10I", elf, sections + stride * i) for i in range(count)]
    names = table[strings][4]
    code, = (s for s in table if elf[names + s[0]:].split(b"\0", 1)[0] == b".text")
    rom = bytearray(elf[code[4]:code[4] + code[5]])
    rom[189] = (-25 - sum(rom[160:189])) & 255  # header checksum
    return bytes(rom)


def build_sample(tools):
    ROMS.mkdir(parents=True, exist_ok=True)
    for name, make in (("Sunseed", sunseed), ("Battery", battery)):
        (ROMS / f"{name}.gba").write_bytes(make(tools))
    shutil.copy2(REPO / "ios/Packages/Grove/LICENSE", ROMS / "LICENSE.txt")
    print(f"Built {ROMS / 'Sunseed.gba'}", flush=True)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("step", nargs="?", choices=["build", "sample", "check"], default="build")
    step = a.parse_args().step
    LOCAL.mkdir(parents=True, exist_ok=True)
    tools = Tools()
    if step != "sample":
        for name in ARCHIVES: fetch(name)
        build_mgba(tools)
        build_player(tools)
    if step != "build":
        build_sample(tools)
    if step == "check":
        sys.exit(subprocess.run([sys.executable, str(HOST / "tests/check.py"), str(OUT), str(ROMS)]).returncode)


if __name__ == "__main__":
    main()
