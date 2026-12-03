# Pit-Fighter (Atari-G1) for the Analogue Pocket

<img src="https://github.com/Gm0rk/arcade-atari-g1_pocket/blob/main/images/pitfight.png" alt="Pit-Fighter">

> **AI disclosure:** this core was developed using AI, Gm0rk's MiSTer Atari G1 core, and MAME as a reference.
> (Claude, by Anthropic - Opus 5.5 & Sonnet 5.5).

A port of [Gm0rk's MiSTer Atari G1 core](https://github.com/Gm0rk/Arcade-Atari-G1_MiSTer) to the Analogue Pocket.
**Pit Fighter**.

## Games

| Game | Pocket core | Sets | Title Screen | Gameplay |
|---|---|---|---|---|
| Pit Fighter (Atari Games, 1990) | `Gm0rk.AtariG1_PitFight` | pitfight | <img src="https://github.com/Gm0rk/arcade-atari-g1_pocket/blob/main/images/Pit_Fighter.png" width="400" alt="Pit-Fighter title screen"> | <img src="https://github.com/Gm0rk/arcade-atari-g1_pocket/blob/main/images/Pit_Fighter2.png" width="400" alt="Pit-Fighter gameplay"> |


> **Note:** Hydra can be built (revision `AtariG1_Hydra`) but is not supported.

## Layout

| | |
|---|---|
| `core.json`, `data.json`, `video.json`, `audio.json`, `input.json`, `interact.json`, `variants.json`, `info.txt` | openFPGA definition files (`make_release.py` fills in `core.json`, `input.json` and `interact.json` for each game) |
| `dist/` | `games.json` (one entry per core: name, platform, bitstream, button labels, Core Settings), platform images, the icon |
| `pocket_release.json` | the Pocket release packager's profile (made from `dist/games.json` by `make_release.py --profile`), with `tools/g1_rom_format.py` |
| `src/fpga/` | Quartus project `AtariG1.qpf`: revisions `AtariG1_PitFight` and `AtariG1_Hydra`; `atari_g1.tcl` (the settings and files both share), `core/core_top.v`, the PLL, the SDC, Analogue's `apf/` framework, `build_all.bat`/`.sh`, `clean.bat` |
| `rtl/` | the G1 core's RTL (MiSTer build 165; seven files changed for the Pocket, listed in `docs/POCKET_PORT.md`) |
| `rtl/pocket/` | the Pocket glue: the system wrapper, the ROM loader, work RAM in the SRAM, the save slot and Core Settings, Status Boxes (debug builds only) |
| `tools/` | `make_release.py` (each core), `pocket_rom_pack.py` (MRA + MAME zip -> `.rom`), `g1_rom_format.py`, `pocket_rom_builder/` (the Pocket ROM Builder app and its readme), `rbf_reverse.py`, `make_images.py` |
| `sim_pocket/` | lint, the whole-system simulation, the packer and release checks, the video timing check |
| `mra/` | the MRAs (used by the packer) |

## Build and install

1. Quartus Prime Lite 18.1: open `src/fpga/AtariG1.qpf` and compile the revision
   (Project > Revisions): `AtariG1_PitFight`. It writes `src/fpga/output_files/AtariG1_PitFight.rbf`
   (`src/fpga/build_all.bat` compiles both revisions).
2. `python tools/make_release.py --out release` lays out every core whose `.rbf` is there
   (`--cores AtariG1_PitFight` for some only, `--zip` for zips), or use the Pocket release packager
   with `pocket_release.json`.
3. A ROM file for each set, into the core's `Assets/atari_g1/common/`, for example
   `python tools/pocket_rom_pack.py --mra "mra/Pit Fighter (rev 9).mra" --zips <MAME roms folder> --release release`
   (`--all mra` for every set).
4. Copy `Cores`, `Platforms` and `Assets` from `release/` onto the root of the Pocket's SD card.
5. On the Pocket: openFPGA, Arcade, Pit Fighter, then its `.rom` file.

ROM zips are not included. The packer checks the image's md5 against the MRA.

## Building ROM files with "Pocket ROM Builder"

The `.rom` files can also be built with "Pocket ROM Builder",
[`pocket_rom_builder_gui.py`](tools/pocket_rom_builder/pocket_rom_builder_gui.py) in
[`tools/pocket_rom_builder`](tools/pocket_rom_builder): a window where you pick the MRA folder and
your MAME zips, tick the games and build. This version is made for the G1 core and writes its file
layout. How to use it: [its readme](tools/pocket_rom_builder/README.md).

## Credits and license

- [MAME](https://www.mamedev.org/), the reference for the hardware's behaviour (`atarig1.cpp`
  and the files the MiSTer core lists): Aaron Giles. No MAME code is compiled into the core.
- [fx68k](https://github.com/ijor/fx68k): Jorge Cwik (the 68000)
- T65: Daniel Wallner, Mike Johnson, Wolfgang Scherr and Morten Leikvoll (the JSA II's 6502)
- [JT51 and JT6295](https://github.com/jotego): Jose Tejada (jotego) (the YM2151 and OKI6295)
- [openFPGA core template](https://github.com/open-fpga/core-template): Analogue

The core is released under the GNU General Public License v3.0 or later (`LICENSE`). fx68k, T65,
JT51 and JT6295 keep their own licenses and authorship. `src/fpga/apf/` and `core_bridge_cmd.v` are
Analogue's openFPGA framework from the core template and stay under the license in their own file
headers.

No ROM data is included or distributed.