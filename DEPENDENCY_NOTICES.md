# superdream dependency notices

These notices accompany the source handoff described in [Source and rebuild](DEPENDENCY_REBUILD.md). Keep this file, that guide and the files in `notices/` together. The app source ZIPs contain the app and build helpers. The helpers obtain mGBA separately. The local build links a static emulator library into **superdream classic** and **superdream**. The optional **GroveDemo** uses the sample graphics modules without the emulator.

## Emulator

[mGBA 0.10.5 source archive](https://codeload.github.com/mgba-emu/mgba/tar.gz/refs/tags/0.10.5)

mGBA is Copyright © 2013 – 2022 Jeffrey Pfau. The upstream README identifies the [Mozilla Public License version 2.0](notices/mgba-MPL-2.0.txt). Individual source files carry their own notices and years. Retain those notices with the corresponding source.

The reviewed library contains both Game Boy and Game Boy Advance cores, the configuration reader and audio resampler below. The two libraries described next have separate upstream terms.

## Configuration reader

**inih** · Copyright (C) 2009-2020, Ben Hoyt.

[New BSD license and disclaimer](notices/inih-BSD-3-Clause.txt). The upstream license file records Copyright (c) 2009, Ben Hoyt. The 2009–2020 range is from the shipped `ini.c` and `ini.h` headers. Both files identify BSD-3-Clause.

## Audio resampler

**blip_buf 1.1.0** · Library Copyright (C) 2003-2009 Shay Green.

The library source specifies the [GNU Lesser General Public License, version 2.1](notices/blip_buf-LGPL-2.1.txt) or, at the recipient’s option, any later version. The audio driver uses this library for sample-rate conversion. See the original distribution and warranty notice in `src/third-party/blip_buf/blip_buf.c` in the mGBA source archive.

## Built-in data in the static library

The paths below refer to the pinned tag. The iOS builds compile these files even when the app supplies no cartridge or external BIOS. The [offline test](DEPENDENCY_REBUILD.md#offline-simulator-source-and-relink-test) links a small client. Its map shows which symbols that particular program pulls from the library. An app link can discard unused code and data.

| Item | Evidence and remaining questions |
| --- | --- |
| GBA firmware replacement | `src/gba/memory.c` line 54 selects `hleBios`. The probe map shows 16 KiB for this symbol from `hle-bios.c.o`. CMake compiles the checked-in C array alongside the services in `src/gba/bios.c`. The C file has no leading notice. `src/gba/hle-bios.s` credits Jeffrey Pfau, 2013–2014, under MPL 2.0. `hle-bios.make` describes assembly, binary extraction and conversion with xxd. The handoff includes both files. Regeneration and byte comparison remain open. |
| Game Boy startup graphics | `src/gb/gb.c` lines 26–28 contain four-byte header signatures and an eight-byte registered trademark glyph. Lines 731–755 read logo bytes from the cartridge and write the built-in glyph separately. `src/gba/sio/gbp.c` lines 19–30 and 64–68 use a palette and hash to detect a logo. The probe retains the palette. Review the origin and use of these constants and the glyph. |
| Fonts and other resources | The archive contains `res/font.png`, `res/font-new.png`, `res/font2x.png` and GUI font code. Neither SDK’s recorded target inputs list those images, `src/util/gui/font.c` or `font-metrics.c`. The source handoff omits them. Check final app resources separately. |
| Character conversion | `src/util/gbk-table.c` defines `gbkUnicodeTable`, used by `src/util/string.c` lines 336–357. The probe map shows 0xBC04 bytes. The file has no leading notice. Its source data, generation history and terms remain unresolved. |
| Device and cartridge data | `src/gb/overrides.c` includes color palettes and cartridge mappings. The probe retains `_gbcOverrides`. `src/gba/overrides.c` includes game-specific settings. `src/gba/cart/ereader.c` lines 32–177 contain encoding, calibration, header and error correction tables. Review data provenance separately from the MPL file headers. |

The only recorded files under `src/third-party/` were inih’s C file and header and blip_buf’s C file. The probe map includes `ini_parse_stream` and `blip_new`. The tag also bundles zlib, libpng, SQLite, LZMA and Discord RPC with RapidJSON and MinGW thread headers. Their presence in the tag or its license directory does not show that the app links them. Recheck the inputs if build options change.

## Additional acknowledgments

- `src/gba/cart/vfame.c` and `include/mgba/internal/gba/cart/vfame.h` credit taizou, Copyright (c) 2016, under MPL 2.0. The C file includes reordering tables and initialization bytes.
- `include/mgba-util/common.h` line 258 credits Stack Overflow answer 2390626 for an adaptation in an MSVC-only branch. The source handoff includes that header. Review the attribution and terms for source redistribution.
- `include/mgba/core/blip_buf.h` identifies version 1.1.0 without a separate license statement. Confirm the header’s coverage before redistribution.

- MurmurHash3 in `src/util/hash.c` is credited to Austin Appleby. The author places the implementation in the public domain and disclaims copyright to that source code.
- CRC code in `src/util/crc32.c` carries the notice “COPYRIGHT (C) 1986 Gary S. Brown. You may use this program, or code or tables extracted from it, as desired without restriction.”
- The iOS build also uses platform frameworks and links the SDK’s zlib and Compression libraries. Build tools, Apple SDKs, signing material and a compiled simulator or device app are outside these source archives.

## Verifying the accompanying texts

The files below preserve the exact bytes and line endings from the pinned source archive. Paths in the second column are relative to its top-level directory. The two third-party licenses also match the corresponding upstream copies under `res/licenses/`.

| Accompanying file | Upstream location | SHA-256 |
| --- | --- | --- |
| [mgba-MPL-2.0.txt](notices/mgba-MPL-2.0.txt) | `LICENSE` | `fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85` |
| [inih-BSD-3-Clause.txt](notices/inih-BSD-3-Clause.txt) | `src/third-party/inih/LICENSE.txt` | `9ae3b39e83e9158e44b67733baa3bb2d84e80efdcfb14a5820210a42c7abdf7f` |
| [blip_buf-LGPL-2.1.txt](notices/blip_buf-LGPL-2.1.txt) | `src/third-party/blip_buf/license.txt` | `319daefe38ebeead3df178e5937898a52d67c0c795f54f1c0bb10ac3b9cffb63` |

## Windows port dependencies

The Windows port links the same mGBA 0.10.5 (including inih and blip_buf 1.1.0) and optional Draco 1.5.9 sources, plus the dependencies below. `windows/setup.py` downloads and verifies them into `.local/windows/`.

- **SDL3 3.4.22** · Copyright (C) 1997-2026 Sam Lantinga. [zlib License](notices/sdl3-Zlib.txt). Used for windowing, input and Classic player audio output (`SDL3.dll`).
- **Brotli 1.2.0** · Copyright (c) 2009, 2010, 2013-2016 by the Brotli Authors. [MIT License](notices/brotli-MIT.txt). Compiled into the Windows `Compression` shim.
- **LZFSE 1.0** · Copyright (c) 2015-2016, Apple Inc. [BSD-3-Clause](notices/lzfse-BSD-3-Clause.txt). Compiled into the Windows `Compression` shim.
- **zlib 1.3.1** · Copyright (C) 1995-2024 Jean-loup Gailly and Mark Adler (upstream `LICENSE` carries 1995-2022). [zlib License](notices/zlib-Zlib.txt). Compiled into the Windows `zlib` and `Compression` shims. `zlib.h` marks one local alteration (`__asm__("sd_zlib_crc32")` on `crc32`) to avoid a static-link symbol collision with mGBA's `crc32`.
- **TweetNaCl 20140427 (Ed25519)** · Public domain (Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter Schwabe, Sjaak Smetsers). Field and group arithmetic in `windows/CartridgeUI/native/ed25519.c`, paired with Windows CNG SHA-512.
- **Slang** · [Apache-2.0 with LLVM Exception](notices/slang-Apache-2.0.txt). Build-time shader compiler (`slangc`) for `windows/Shims/QuartzCore/shaders/Compositor.slang`; not linked into or redistributed with the runtime binaries.
- **Platform and toolchain components** · Vulkan SDK headers and shader tools (`glslangValidator`, `spirv-opt`, `spirv-val`, Apache-2.0 / MIT per SDK component), Swift Windows runtime and Foundation (Apache-2.0 with Runtime Library Exception), and Microsoft Visual C++ Redistributable DLLs (Microsoft Software License Terms). Standalone bundles created by `windows/package.py` include the required runtime DLLs and notices.

### Verifying the Windows accompanying texts

The files below use LF line endings and preserve the upstream license texts from the pinned releases.

| Accompanying file | Upstream location | SHA-256 |
| --- | --- | --- |
| [sdl3-Zlib.txt](notices/sdl3-Zlib.txt) | SDL 3.4.22 `LICENSE.txt` | `1c040b8271b37e5076359f8fd54240e371114112924d2df81ef87c7d6a1dfdfd` |
| [brotli-MIT.txt](notices/brotli-MIT.txt) | Brotli 1.2.0 `LICENSE` | `3d180008e36922a4e8daec11c34c7af264fed5962d07924aea928c38e8663c94` |
| [lzfse-BSD-3-Clause.txt](notices/lzfse-BSD-3-Clause.txt) | LZFSE 1.0 `LICENSE` | `2a20082c2219edbbdb2e862a0566ba4f762a564ade7c04b09250ae4464bc4b32` |
| [zlib-Zlib.txt](notices/zlib-Zlib.txt) | zlib 1.3.1 `LICENSE` | `845efc77857d485d91fb3e0b884aaa929368c717ae8186b66fe1ed2495753243` |
| [slang-Apache-2.0.txt](notices/slang-Apache-2.0.txt) | Slang `LICENSE` (LF) | `b738d98b7725414b534c119ac66126876b8cbd40aa8ae48210db190714b81670` |
