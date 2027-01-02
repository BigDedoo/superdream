"""Build test cartridges from source on Windows, with no commercial data.

  python windows/host/tests/sunseed.py OUT_DIR

Writes sunseed.gba (ios/Packages/Grove, assembled with the Swift toolchain's
clang in place of xcrun) and battery.gba (battery.s, writes SRAM every frame).
"""
import importlib.util, json, pathlib, shutil, struct, subprocess, sys, tempfile

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.insert(0, str(REPO / "windows"))
import build as port


def clang():
    env = port.environment()
    path = next(v for k, v in env.items() if k.upper() == "PATH")
    return shutil.which("clang", path=path)


def grove():
    spec = importlib.util.spec_from_file_location("grove_fixture", REPO / "ios/Packages/Grove/fixture.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    real = subprocess.run
    def run(command, **options):
        # Without Xcode, newer versions of fixture.py leave xcrun out.
        if command[0] == "xcrun":
            command = command[1:]
        if command[0] == "clang":
            command = [clang(), *command[1:]]
        return real([str(c) for c in command], **options)
    module.subprocess = type("Proxy", (), {"run": staticmethod(run)})
    return module.cartridge()


def assemble(source):
    with tempfile.TemporaryDirectory() as tmp:
        obj = pathlib.Path(tmp) / "a.o"
        subprocess.run([clang(), "-target", "armv4t-none-eabi", "-c", str(source), "-o", str(obj)], check=True)
        elf = obj.read_bytes()
    sections, = struct.unpack_from("<I", elf, 32)
    stride, count, strings = struct.unpack_from("<HHH", elf, 46)
    table = [struct.unpack_from("<10I", elf, sections + stride * i) for i in range(count)]
    names = table[strings][4]
    for s in table:
        if elf[names + s[0]:].split(b"\0", 1)[0] == b".text":
            text = bytearray(elf[s[4]:s[4] + s[5]])
    text[189] = (-25 - sum(text[160:189])) & 255
    return bytes(text)


def main():
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "sunseed.gba").write_bytes(grove())
    (out / "battery.gba").write_bytes(assemble(HERE / "battery.s"))
    print(out)


if __name__ == "__main__":
    main()
