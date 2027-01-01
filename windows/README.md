# superdream classic on Windows

A small first step towards Windows. `superdream-classic.exe` plays Game Boy, Game Boy Color and Game Boy Advance games with
their original picture. It compiles the emulator bridge in `ios/Platform/Core` unchanged, on mGBA 0.10.5 and SDL 3. There are
no 3D graphics and no Emerald code here, and nothing below `ios/` changes.

No commercial game is included or downloaded. Sunseed, the project's own sample, is enough to try it.

## Build and check

On 64-bit Windows 10 or 11, install Python 3.10+ and Visual Studio or its Build Tools with **Desktop development with C++**,
including **C++ CMake tools** and **C++ Clang tools for Windows**. Then, from the repository root:

```sh
python windows/setup.py check
```

This downloads mGBA and SDL with pinned SHA-256 digests, builds the player and two test cartridges, and runs the checks
without opening a window. Everything stays in `.local/windows`. To play the sample:

```sh
.local\windows\classic\superdream-classic.exe .local\windows\sample\Sunseed.gba
```

`python windows/setup.py` builds only the player, `python windows/setup.py sample` only the cartridges.

## What the checks cover

`host/tests/check.py` starts a new process for every step.

- **Input.** Sunseed has the revision that the Grove package expects. The D-pad moves the bee, each direction differs, and the
  same input gives the same picture.
- **Relaunch.** Sunseed is closed in mid-flight with keys held and opened again, twice. The picture is identical to an
  uninterrupted run.
- **Saves.** Sunseed has no battery save, so `battery.s` counts frames in one. The game saves, ends without closing, opens and
  saves again. Progress never goes back, even within the same second.
- **Damage.** Truncated, changed and foreign states are refused, and the game starts cleanly from the battery save.

`python windows/host/tests/live.py .local/windows/classic .local/windows/sample` opens a real window for about 20 seconds. It
kills the program, reopens the recent game, pauses, closes, and plays Sunseed with sound through a virtual gamepad.

## Keys

| | |
| --- | --- |
| Arrows, WASD, D-pad, stick | Move |
| X / Z | A / B. Gamepads follow the printed letters. Without letters the right button is A |
| Q / E, triggers, shoulders | L / R |
| Enter, Backspace | Start, Select |
| Ctrl+O, drag and drop | Open a game |
| F1 | All keys: states, fast forward, volume, full screen, screenshots |

## Data

Everything is in `%LOCALAPPDATA%\SuperdreamPort`, or the folder in `SD_DATA`. `<sha1>` identifies the game.

| | |
| --- | --- |
| `<sha1>.sav` | The battery save, written shortly after the game saves |
| `<sha1>-v1.state` | The exact place at the last exit, in mGBA's own format |
| `<sha1>-v1.state.sha256` | Digests of that state and of the battery save it belongs to. If either differs, the game starts from the battery save |
| `SaveBackups/<sha1>/` | The last ten distinct battery saves, copied when a game opens |
| `States/<sha1>/` | Save states |

## Not here yet

An installer, a library of games, graphics packs, and any 3D. Tried on one Windows 11 PC only.

Read [LICENSING.md](../LICENSING.md), [TRADEMARKS.md](../TRADEMARKS.md) and [DEPENDENCY_NOTICES.md](../DEPENDENCY_NOTICES.md)
before passing on a build. SDL 3 uses the zlib license.
