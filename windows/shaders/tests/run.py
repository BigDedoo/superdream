"""Checks the shader compiler against a CPU reference and Metal's rasterization conventions.

  python windows/shaders/tests/run.py [case...] [--no-opt] [--validate]      (needs `pip install vulkan numpy`)
  SD_GPU=part-of-a-name chooses the GPU

Each kernel in cases/*.metal is compiled twice from the same preprocessed text: by the translator to SPIR-V, run on
the GPU, and by clang as C++ with the small metal_stdlib of cpu_stdlib.py, run on the CPU. Results must agree to 2e-3, or to
four times the amount by which the reference moves when its inputs, or the
arguments of fract() and results of dot(), change by one unit in the last place.
"""
import ctypes, json, os, pathlib, re, struct, subprocess, sys, zlib
import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent), str(HERE.parents[1])]
import build                    # noqa: E402  windows/shaders/build.py
import cpu_stdlib               # noqa: E402
from gpu import Gpu, use_layers # noqa: E402

WORK = build.WORK / "tests"
THREADS = 1024
SIZES = {"Wide": 176, "Vertex": 20}


def environment():
    """MSVC headers for clang on Windows, from .local/windows/env.cmd. Elsewhere clang finds its own."""
    if not build.WINDOWS: return None
    cache = WORK / "env.json"
    env_cmd = build.LOCAL / "env.cmd"
    if not env_cmd.is_file():
        sys.exit(f"{env_cmd} is missing. Run: python windows/setup.py")
    if not cache.exists() or env_cmd.stat().st_mtime > cache.stat().st_mtime:
        text = subprocess.run(f'"{env_cmd}" set', shell=True, capture_output=True, text=True, errors="replace").stdout
        cache.write_text(json.dumps(dict(l.split("=", 1) for l in text.splitlines() if "=" in l)))
    return json.loads(cache.read_text())


def open_library(path):
    """The reference may call functions of other files that no kernel here reaches, so they are missing.
    Windows is told to accept that by the linker. Elsewhere they must be looked up when called, but ctypes always looks up all at once."""
    if build.WINDOWS: return ctypes.CDLL(str(path))
    system = ctypes.CDLL(None)
    system.dlopen.restype, system.dlopen.argtypes, system.dlerror.restype = ctypes.c_void_p, [ctypes.c_char_p, ctypes.c_int], ctypes.c_char_p
    handle = system.dlopen(os.fsencode(path), os.RTLD_LAZY)
    if not handle: sys.exit(system.dlerror().decode())
    return ctypes.CDLL(str(path), handle=handle)


def cpu_library(name, text, kernels):
    """Two builds of the reference: plain arithmetic, and with fused multiply-adds."""
    # function constants are never supplied in these tests
    text = re.sub(r"constant (bool|uint) (\w+) \[\[function_constant\(\d+\)\]\];", r"static const \1 \2 = 0;", text)
    # `c ? a.xy : b.zw` needs values, where the reference has two different swizzle types
    text = re.sub(r"\? ?([\w.\[\]]+\.[xyzw]{2,4}) ?: ?([\w.\[\]]+\.[xyzw]{2,4})\b", r"? +\1 : +\2", text)
    # and a swizzle of a swizzle (`.zy.yx`) is folded into one
    text = re.sub(r"\.([xyzw]{2,4})\.([xyzw]{1,4})\b", lambda m: "." + "".join(m[1]["xyzw".index(c)] for c in m[2]), text)
    # T is deduced as float3 from a swizzle in Metal, here it would be the swizzle type
    text = text.replace("twice(A.xyz)", "twice(+A.xyz)").replace("twice(in[id * 4].xyz)", "twice(+in[id * 4].xyz)")
    source = [cpu_stdlib.header(text), "\nusing namespace metal;\n", text, "\nstruct Any { void *p; template <class T> operator T *() const { return (T *)p; } template <class T, class = std::enable_if_t<!std::is_pointer_v<T>>> operator T &() const { return *(T *)p; } };\n"]
    for k in kernels: source.append(f'extern "C" EXPORT void run_{k}(void *a, void *b, void *c, void *d, unsigned n) {{ for (unsigned i = 0; i < n; i++) {k}(Any{{a}}, Any{{b}}, Any{{c}}, Any{{d}}, i); }}\n')
    path, libraries = WORK / f"{name}.cpp", []
    path.write_text("".join(source), encoding="utf-8")
    for kind, flags in (("plain", ["-ffp-contract=off"]), ("fused", ["-mfma", "-ffp-contract=fast"])):
        library = WORK / f"{name}_{kind}{'.dll' if build.WINDOWS else '.so'}"
        system = ["-Wl,/FORCE:UNRESOLVED"] if build.WINDOWS else ["-fPIC", "-Wl,-z,lazy"]       # see open_library
        p = subprocess.run([build.clang(), "-shared", "-O1", "-mf16c", "-std=c++20", *flags, "-Xclang", "-cl-single-precision-constant", "-w", "-Wno-user-defined-literals",
                            str(path), *system, "-o", str(library)], capture_output=True, text=True, env=environment(), timeout=300)
        if p.returncode: sys.exit(f"reference compile of {name} failed\n" + "\n".join(l for l in (p.stdout + p.stderr).splitlines() if "error" in l or "unresolved" in l)[:6000])
        libraries.append(open_library(library))
    return libraries


def aligned(x):
    """A 64-byte aligned copy, since the reference uses aligned vector types."""
    room = np.zeros(x.nbytes + 64, "u1")
    start = -room.ctypes.data % 64
    y = room[start:start + x.nbytes].view(x.dtype).reshape(x.shape)
    y[...] = x
    return y


def run_cpu(lib, kernel, *buffers, jitter=0.):
    ctypes.c_float.in_dll(lib, "jitter").value = jitter
    buffers = [aligned(b) for b in buffers]
    getattr(lib, f"run_{kernel}")(*(ctypes.c_void_p(b.ctypes.data) for b in buffers), THREADS)
    return buffers[1], buffers[3]


def compute_tests(gpu, optimize):
    only = [x for x in sys.argv[1:] if not x.startswith("-")]
    failed = count = values = 0
    for case in sorted((HERE / "cases").glob("*.metal")):
        if case.name == "raster.metal" or only and case.stem not in only: continue
        extra = [HERE / "cases", build.IOS / "Packages/Emerald/Sources"]
        text = build.preprocess(case, extra=extra)
        kernels = re.findall(r"^kernel void (\w+)\(", case.read_text("utf-8"), re.M)
        files, errors, _, _ = build.build_library([(build.relative(case), text)], 1, optimize, WORK, "test_", kernels)
        if errors: sys.exit("\n".join(errors))
        plain, fused = cpu_library(case.stem, text, kernels)
        for k in kernels:
            rng = np.random.default_rng(zlib.crc32(k.encode()))
            a = rng.uniform(-2, 2, (THREADS, 4, 4)).astype("f4")
            scene = rng.uniform(.1, 1.5, 4096).astype("f4")
            raw = rng.integers(0, 256, 176 * THREADS + 4096, dtype="u1")
            if k in ("reading", "writing"):             # bools hold 0 or 1
                w = raw[:176 * THREADS].reshape(THREADS, 176)
                for at in (38, 39, 40, 64): w[:, at] &= 1
            out = np.zeros((THREADS, 4, 4), "f4")
            mine, cpu_raw = run_cpu(plain, k, a, out, scene, raw)
            result = gpu.compute(WORK / f"test_{k}.spv", {0: a.tobytes(), 1: out.tobytes(), 2: scene.tobytes(), 3: raw.tobytes()}, (THREADS, 1, 1), (32, 1, 1))
            got = np.frombuffer(result[1], "f4").reshape(out.shape)
            with np.errstate(all="ignore"):
                base = 2e-3 * np.maximum(1, np.abs(mine))
                strict = (np.abs(got - mine) <= base) | (np.isnan(got) & np.isnan(mine)) | (got == mine)
                # How far the reference itself moves when rounding differs: hashes and floors magnify the last bit.
                spread = np.zeros_like(mine)
                for lib, to, jitter in ((fused, 0, 0), (plain, 1, 0), (plain, -1, 0), (plain, 0, 1.2e-7), (plain, 0, -1.2e-7),
                                        (plain, 0, 2.4e-7), (plain, 0, -2.4e-7), (fused, 1, 1.2e-7), (fused, -1, -1.2e-7)):
                    x, s = (np.nextafter(v, np.float32(to * np.inf)) if to else v for v in (a, scene))
                    if k == "halves": x = a * np.float32(1 + to * 2 ** -10)      # the last place of a half
                    spread = np.fmax(spread, np.abs(run_cpu(lib, k, x, out, s, raw, jitter=jitter)[0] - mine))
                good = strict | (np.abs(got - mine) <= base + 4 * spread)
            bytes_ok = True
            if k == "writing":
                w, c = (np.frombuffer(x, "u1")[:176 * THREADS].reshape(THREADS, 176) for x in (result[3], cpu_raw.tobytes()))
                used = np.ones(176, bool); used[PADDING] = False
                # `k.x *= 2` of a random NaN: any NaN will do
                kx, ck = (np.ascontiguousarray(x[:, 160:162]).view("f2")[:, 0] for x in (w, c))
                nans = np.isnan(kx) & np.isnan(ck)
                same = (w == c) | ~used; same[nans, 160:162] = True
                bytes_ok = same.all()
                if not bytes_ok:
                    print("   differing byte offsets:", np.nonzero(~same.all(0))[0])
                    print("   k.x gpu/cpu:", [(x, y) for x, y, n in zip(kx, ck, nans) if x != y and not n][:5])
            fine = good.all() and bytes_ok and np.ptp(mine[np.isfinite(mine)]) > 0
            count += 1; failed += not fine; values += good.size
            print(f"{'ok  ' if fine else 'FAIL'} {case.stem}/{k}: {good.sum()} of {good.size} values agree, {(good & ~strict).sum()} of them only within the reference's own rounding spread" + (", all written bytes agree" if k == "writing" and bytes_ok else ""))
            if not fine:
                for i, r, c in np.argwhere(~good)[:6]: print(f"   thread {i} OUT({r}).{'xyzw'[c]}: gpu {got[i, r, c]!r} cpu {mine[i, r, c]!r} spread {spread[i, r, c]!r}")
                print("   failing outputs:", {f"OUT({r}).{'xyzw'[c]}": int(n) for (r, c), n in np.ndenumerate((~good).sum(0)) if n})
    print(f"{count - failed} of {count} kernels agree with the CPU reference ({values} values) on {gpu.name}")
    return failed


# Padding of struct Wide, which Metal leaves undefined
PADDING = [21, 22, 23, *range(41, 44), *range(57, 60), *range(65, 68), *range(81, 84), *range(88, 96), 108, 109, 110, 111, 12, 13, 14, 15,
           124, 125, 126, 127, 140, 141, 142, 143, 156, 157, 158, 159, 166, 167, *range(170, 176)]


def raster_tests(gpu, optimize):
    case = HERE / "cases/raster.metal"
    _, errors, _, _ = build.build_library([(build.relative(case), build.preprocess(case))], 1, optimize, WORK, "test_")
    if errors: sys.exit("\n".join(errors))
    n, failed = 8, 0
    # covers the target; on the screen: top left -> top right -> bottom left, which is clockwise. uv is 0,0 at the top left.
    triangle = [(-1, 1, 0, 0), (3, 1, 2, 0), (-1, -3, 0, 2)]
    for title, order, front in (("clockwise", (0, 1, 2), 1.0), ("counter-clockwise", (0, 2, 1), 0.0)):
        points = struct.pack("12f", *(x for i in order for x in triangle[i]))
        a, b = (np.frombuffer(t, "f4").reshape(n, n, 4) for t in gpu.draw(WORK / "test_rasterVertex.spv", WORK / "test_rasterFragment.spv", 3, n, {2: points}, targets=2))
        y, x = np.mgrid[0:n, 0:n] + .5
        want_a = np.stack([x, y, np.ones_like(x), np.ones_like(x)], -1)
        want_b = np.stack([x / n, y / n, np.full_like(x, 7.75), np.full_like(x, front)], -1)
        for label, got, want in (("position, dfdx, dfdy", a, want_a), ("varyings by name, flat, front_facing", b, want_b)):
            ok = np.allclose(got[:, 1:], want[:, 1:], atol=1e-4) and (got[:, 0] == -1).all()       # column 0 is discarded
            failed += not ok
            print(f"{'ok  ' if ok else 'FAIL'} raster/{title}: {label}")
            if not ok: print(got[2, :3], want[2, :3])
    return failed


if __name__ == "__main__":
    for d in (WORK, build.WORK / "glsl", build.WORK / "cache"): d.mkdir(parents=True, exist_ok=True)
    optimize = "--no-opt" not in sys.argv
    use_layers(build.vulkan_bin())
    gpu = Gpu("--validate" in sys.argv)
    bad = compute_tests(gpu, optimize) + raster_tests(gpu, optimize)
    for m in dict.fromkeys(gpu.messages): print("validation:", m[:700])
    bad += len(gpu.messages)
    sys.stdout.flush()
    os._exit(bool(bad))         # skips tearing down Vulkan objects one by one
