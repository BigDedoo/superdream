# superdream on Windows

Two programs share one data folder:

- `superdream.exe` runs the iOS app's own code for Pokémon Emerald (English or French) with 3D graphics, over the frameworks in
  `windows/Shims`. It needs a graphics card with a Vulkan 1.3 driver.
- `superdream-classic.exe` shows the original picture of any Game Boy, Game Boy Color or Game Boy Advance game. It uses only
  the emulator bridge in `ios/Console/Core.c` and SDL3. The launcher opens it for every game that has no 3D version.

No cartridge image is included or downloaded. You need your own.

## Build

Prerequisites on 64-bit Windows 10 or 11: Visual Studio Build Tools (MSVC x64) with CMake, Swift 6.4+ for Windows, the
Vulkan 1.3 SDK, and Python 3.10+.

From the repository root:

```sh
python windows/setup.py                     # fetches & verifies third-party libs into .local/windows/ and builds mGBA
python windows/build.py Classic Host -j 8   # builds superdream-classic.exe and superdream.exe
python windows/shaders/build.py             # compiles Metal shaders and the compositor to SPIR-V
python windows/package.py --zip             # builds a standalone folder and ZIP
```

`windows/setup.py` downloads and verifies the pinned mGBA, SDL3, zlib, Brotli and LZFSE dependencies into
`.local/windows/`. `SD_OUT` selects an alternate build directory. `package.py` converts the handheld HEIC photographs to
PNG and needs Pillow and `pillow-heif` (`python -m pip install pillow pillow-heif`).

To run from the build folder without packaging:

```sh
python windows/package.py --hardware .local/windows/hardware   # once: photographs of the handheld as PNG
```

Then run `superdream.exe` with `SD_SHADERS`, `SD_HARDWARE`, and optionally `SD_CONTENT` pointing to your compiled shaders,
hardware directory, and local unpacked graphics directory (if not using the downloaded pack).

## Keys

| | Both programs |
| --- | --- |
| Arrows, WASD, D-pad, stick | Move |
| X / Z | A / B. Gamepads follow the printed letters; without letters the right button is A |
| Q / E, triggers, shoulders | L / R |
| Enter, Backspace or right Shift | Start, Select |
| Tab / F3 | Fast forward (`superdream.exe`: hold Tab or press F3 to toggle 4×; classic: hold Tab) |
| F2 | A and S become L and R, arrows move |
| F8 | Keep running in the background, or pause |
| F11, Alt+Enter | Full screen |
| F12 | Screenshot, in `Screenshots` of the data folder |
| Ctrl+O, drag and drop | Open another game |

In `superdream.exe`, hold `Tab` or press `F3` to toggle 4× fast forward, `F1` changes between the original and the 3D
picture, `Esc` pauses, and the mouse or a touch screen works like a finger on iOS. In the classic player `F1` lists all
keys: states (`F5`/`F9`, slots `F6`/`F7`, undo `Shift+F9`), fast forward (`Tab`), volume (`-` and `=`), picture size
(`F10`), pause (`P`) and restart (`Ctrl+R`).

## Your own Pokémon models

`Esc`, **Import models…** replaces Pokémon of the public graphics with your own `.glb` files: single files, a `.zip`, a
folder, or a link to a public GitHub repository or a folder in it. [The iPhone guide](../ios/Tools/EMERALD-MODELS.md)
explains the file names, the limits and which Pokémon can move. All others keep one pose. Make your own models or use ones
you have permission to use, and keep third-party models out of issues, pull requests and shared builds.

The same from the command line, for example to try a change to one model:

```sh
superdream game.gba --import my-models --only "Treecko, 25, 255-260"
superdream game.gba --remove-models
```

Installing takes about a minute and as much space as the graphics themselves, about 800 MB, because Windows copies what
iOS can clone. Up to four imports can be installed at a time.

Unlike the iOS app, this importer has no preview, no manual matching and no export. Files whose name fits no Pokémon are
skipped. It needs the graphics that the program installs itself, so it is not available with `SD_CONTENT` or in a copy
packaged with `--graphics`.

## Data

Everything is below `%LOCALAPPDATA%\SuperdreamPort`, or the folder in `SD_DATA`. `<sha1>` identifies the game.

| | |
| --- | --- |
| `<sha1>.sav` | The cartridge's battery save. Both programs use the same file |
| `<sha1>-v1.state` | The exact place at the last exit. Set aside in `SaveBackups` when it does not belong to the `.sav` |
| `<sha1>-v1.state.sha256` | Written by the classic player: digests of that state and of the save it belongs to |
| `SaveBackups/<sha1>/` | The last ten distinct saves, copied when a game opens |
| `States/<sha1>/` | Save states of the classic player |
| `Packs/` | Installed 3D graphics, about 750 MB, and your imported models |
| `Cache/` | Models in preparation. Emptied after they are installed |
| `superdream.json`, `classic.ini` | Settings and the last game |

The iOS app's rolling autosaves are not in this version.

The battery save is written while you play, shortly after the game saves, so it survives a crash of the program.
The graphics come from the project's GitHub releases. `Esc`, **Look for new graphics…** updates them. The signed catalog, every part and every file are verified
with the iOS app's own installer before they are used.

## Automated runs

```sh
superdream-classic game.gba --frames 600 --input walk.tape --screenshot out.png     # no window, as fast as possible
superdream game.gba --frames 600 --keys walk.tape --screenshot out.png --size 1280x720
```

A tape is text: `120 A+RIGHT` holds those keys from frame 120, `130 -` releases them. Both programs count emulated frames.
`--windowed` runs in real time in a window with sound. `--help` lists the rest.

## Tests

```sh
python windows/host/tests/sunseed.py .local/windows/roms                        # builds two homebrew test games (MIT Sunseed + battery)
python windows/host/tests/check.py .local/windows/build/bin .local/windows/roms  # input, resuming and saves, no window
python windows/host/tests/session.py                                             # the iOS session tests over the Windows files
python windows/host/tests/models.py .local/windows/build/bin game.gba DATA_DIR    # imports models it makes, needs the graphics
python windows/host/tests/live.py .local/windows/build/bin .local/windows/roms   # opens a window for about 20 seconds
python windows/shaders/tests/run.py                                             # GPU-vs-CPU shader compiler tests (needs vulkan, numpy)
python windows/Shims/Metal/tests/build.py                                       # Metal/Vulkan shim tests
python windows/Shims/UIKit/tests/build.py                                       # UIKit/QuartzCore shim tests
python windows/CartridgeUI/tests/run.py PACK_DIR SCRATCH_DIR CONTENT_DIR --network   # installer, signatures, saves
```

`PACK_DIR` holds `base.prismpack`, `packs.json` and `packs.json.sig`; `--download` also downloads the whole pack.

## Distribution

Read [LICENSING.md](../LICENSING.md), [TRADEMARKS.md](../TRADEMARKS.md) and
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) first. The Emerald code and graphics are for noncommercial use,
and the superdream name is reserved: a build that you pass on needs a name of its own.
`python windows/package.py --name NAME --source --zip` makes such a build with its source code. `--graphics DIR` also includes an
installed generation of the graphics from `Packs/<sha1>/generations/`, with its notice.
[INTEGRATION.md](INTEGRATION.md) explains how the iOS sources are adapted.
