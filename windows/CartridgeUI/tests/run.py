"""Build and run the CartridgeUI tests: run.py PACK_DIR SCRATCH_DIR [CONTENT_DIR] [--network] [--download]

The tests need internals, so they are compiled together with the module's data-only sources. A stub stands in for
UIKit, which keeps them independent of the UI shims. SD_OUT selects the build folder, as for build.py.
"""
import os, pathlib, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2]))
import build, transform

STUB = "@_exported import Foundation\n@MainActor open class UIViewController { public init() {} }\n"
DEPS = ["zlib", "Darwin", "simd", "Compression", "CryptoKit", "os"]

env, mods = build.environment(), build.modules()
for d in DEPS:
    r, text = build.build(mods, d, False, 3, env)
    if r: sys.exit(f"{d}: {text}")
out = build.OUT / "obj/CartridgeTests"
out.mkdir(parents=True, exist_ok=True)
(out / "UIKit.swift").write_text(STUB)
lib = build.OUT / "lib"


def run(*command, cwd=None):
    path = next(v for k, v in env.items() if k.upper() == "PATH")
    p = subprocess.run([build.shutil.which(command[0], path=path), *map(str, command[1:])], env=env, cwd=cwd, capture_output=True, text=True, errors="replace")
    if p.returncode: sys.exit(p.stdout + p.stderr)


run("swiftc", "-swift-version", "5", "-module-name", "UIKit", "-parse-as-library", "-static", "-emit-library", "-emit-module",
    "-emit-module-path", "obj/CartridgeTests/UIKit.swiftmodule", "-o", "obj/CartridgeTests/UIKit.lib", "obj/CartridgeTests/UIKit.swift", cwd=build.OUT)
m = mods["CartridgeUI"]
objects = []
for source in m.native:
    objects.append(out / (source.name + ".obj"))
    run("clang", "-c", "-std=gnu17", "-O2", "-D_DLL", "-D_MT", "-I", m.include[-1], source, "-o", objects[-1])
sources = [transform.transform(s, build.OUT / "src") for s in m.swift if s.name != "DeckShell.swift"]
includes = [x for n in ["CartridgeUI", *DEPS] for i in mods[n].include for x in ("-I", i)]
program = build.OUT / "bin/cartridge-tests.exe"
program.parent.mkdir(parents=True, exist_ok=True)
run("swiftc", "-swift-version", "5", "-O", "-suppress-warnings", "-parse-as-library", "-module-name", "CartridgeUI", *m.flags, "-I", out, "-I", lib, *includes,
    *sources, pathlib.Path(__file__).with_name("Main.swift"), *objects, out / "UIKit.lib", *(lib / f"{d}.lib" for d in DEPS),
    *(f"-l{l}" for n in ["CartridgeUI", *DEPS] for l in mods[n].link), "-o", program)
path = next(k for k in env if k.upper() == "PATH")
sys.exit(subprocess.run([program, *sys.argv[1:]], env=env).returncode)
