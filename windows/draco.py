"""Google's Draco mesh decoder for the model importer. build.py calls prepare() before it compiles the module DracoBridge.

Version, checksum, file list and local limits come from ios/Tools/draco.py, so both platforms compile the same
sources. Downloads once into .local/windows/draco (or $SD_LOCAL/draco). The archive is verified before it is opened.
"""
import importlib.util, os, pathlib, shutil, tempfile, urllib.request

REPO = pathlib.Path(__file__).resolve().parents[1]
LOCAL = pathlib.Path(os.environ.get("SD_LOCAL", REPO / ".local/windows")).resolve()
WORK = LOCAL / "draco"
spec = importlib.util.spec_from_file_location("ios_draco", REPO / "ios/Tools/draco.py")
pinned = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pinned)
TREE = WORK / pinned.VERSION
UNITS = [TREE / "draco" / f"{u}.cc" for u in pinned.UNITS]
FLAGS = ["-std=c++17", "-DNDEBUG", "-isystem", TREE]


def prepare():
    if all(u.exists() for u in UNITS): return
    WORK.mkdir(parents=True, exist_ok=True)
    archive = WORK / f"draco-{pinned.VERSION}.tgz"
    if not archive.exists():
        part = archive.with_suffix(".part")
        with urllib.request.urlopen(pinned.URL, timeout=60) as response, part.open("wb") as out:
            shutil.copyfileobj(response, out)
        if pinned.digest(part) != pinned.DIGEST: raise SystemExit("Downloaded Draco archive failed SHA-256 verification")
        part.replace(archive)
    elif pinned.digest(archive) != pinned.DIGEST:
        raise SystemExit(f"Draco checksum mismatch. Remove {archive} to retry.")
    work = pathlib.Path(tempfile.mkdtemp(dir=WORK))
    pinned.sources(archive, work)
    shutil.rmtree(TREE, ignore_errors=True)
    work.replace(TREE)
