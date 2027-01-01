"""Makes the data of the ASTC test with Arm's astcenc: python astc.py <astcenc.exe> <folder for the data>
Half of the blocks are random bits, half are synthetic pictures coded by astcenc."""
import pathlib, random, subprocess, sys
import numpy
from PIL import Image

tool, out = sys.argv[1], pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
random.seed(7); numpy.random.seed(7)
ACROSS = 64


def run(*a): subprocess.run([tool, *map(str, a)], check=True, stdout=subprocess.DEVNULL)


for side in (4, 5, 6, 8, 10, 12):
    w, h = ACROSS * side, 32 * side
    y, x = numpy.mgrid[0:h, 0:w]
    p = numpy.stack([x * 255 / w, y * 255 / h, 127 + 120 * numpy.sin(x * y / 90), numpy.where(y < h / 2, 255, x * 3 % 256)], -1)
    p[:, w // 2:, :3] += numpy.random.randint(-60, 60, (h, w - w // 2, 3))
    p[h // 4:h // 3, :, :3] = numpy.random.randint(0, 2, (h // 3 - h // 4, w, 3)) * 255
    Image.fromarray(p.clip(0, 255).astype("uint8"), "RGBA").save(out / "in.png")
    run("-cl", out / "in.png", out / "in.astc", f"{side}x{side}", "-medium", "-silent")
    coded = (out / "in.astc").read_bytes()[16:]
    blocks = coded + random.randbytes(ACROSS * 64 * 16)
    rows = len(blocks) // 16 // ACROSS
    size = lambda n: n.to_bytes(3, "little")
    (out / "all.astc").write_bytes(bytes([0x13, 0xab, 0xa1, 0x5c, side, side, 1]) + size(w) + size(rows * side) + size(1) + blocks)
    (out / f"{side}x{side}.blocks").write_bytes(blocks)
    for kind, flag in (("ldr", "-dl"), ("srgb", "-ds")):
        run(flag, out / "all.astc", out / "all.png", "-silent")
        pixels = numpy.array(Image.open(out / "all.png").convert("RGBA"))
        # astcenc's error colour comes out white here. Apple's and ours is magenta.
        tiles = pixels[h:].reshape(-1, side, ACROSS, side, 4)
        tiles[(tiles == 255).all((1, 3, 4)).nonzero()[0], :, (tiles == 255).all((1, 3, 4)).nonzero()[1]] = [255, 0, 255, 255]
        (out / f"{side}x{side}.{kind}").write_bytes(pixels.tobytes())
for n in ("in.png", "in.astc", "all.astc", "all.png"): (out / n).unlink()
