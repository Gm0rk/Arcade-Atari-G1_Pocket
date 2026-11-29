# Arcade-Atari-G1 for the Analogue Pocket (openFPGA)

A port of [Gm0rk's MiSTer Atari G1 core](https://github.com/Gm0rk/Arcade-Atari-G1_MiSTer) to the Analogue Pocket, built on the openFPGA
core template.

> **AI disclosure:** this core was developed using AI, Gm0rk's MiSTer Atari G1 core, and MAME as a reference.
> (Claude, by Anthropic - Opus 5.5 & Sonnet 5.5).

## Games

**Pit Fighter** (Atari Games, 1990): the supported game. Pocket core `Gm0rk.AtariG1_PitFight`,
built from revision `AtariG1_PitFight`. Sets (MAME `pitfight.zip`): rev 9, rev 7 to rev 2,
rev 1 (2 players), Japan rev 3 (2 players) and the bootleg. Up to three players.

**Hydra:** can be built from this core (revision `AtariG1_Hydra`, Pocket core
`Gm0rk.AtariG1_Hydra`), but is not supported.

## Layout

| | |
|---|---|
| `core.json`, `data.json`, `video.json`, `audio.json`, `input.json`, `interact.json`, `variants.json`, `info.txt` | openFPGA definition files (`make_release.py` writes `core.json`, `input.json` and `interact.json` for each game) |
| `dist/` | `games.json` (one entry per game core: name, platform, bitstream, button labels, Core Settings), platform pictures, the icon |
| `src/fpga/` | Quartus project `AtariG1.qpf` (revisions `AtariG1_PitFight` and `AtariG1_Hydra`), `atari_g1.tcl` (the settings and files both share), `core/core_top.v`, the PLL, the SDC, Analogue's `apf/`, `build_all.bat`/`.sh`, `clean.bat` |
| `rtl/` | the G1 core's RTL (MiSTer build 165; seven files changed for the Pocket, listed in `docs/POCKET_PORT.md`) |
| `rtl/pocket/` | the Pocket glue: the system wrapper, the ROM loader, work RAM in the SRAM, the save slot and Core Settings, Status Boxes (debug builds only) |
| `tools/` | `make_release.py` (each game's core for the SD card), `pocket_rom_pack.py` (MRA + MAME zip -> `.rom`), `g1_rom_format.py` (the same for pocket_packager), `pocket_rom_builder/` (the Pocket ROM Builder app and its readme), `make_images.py`, `rbf_reverse.py` |
| `pocket_release.json` | the release profile for pocket_packager |
| `sim_pocket/` | lint, the whole-system simulation, the packer and release checks, the video timing check |
| `mra/` | the MRAs (used by the packer) |

## Build and install

1. Quartus Prime Lite 18.1: open `src/fpga/AtariG1.qpf`, pick revision `AtariG1_PitFight` or
   `AtariG1_Hydra` (Project > Revisions, or the box in the toolbar) and compile. Both:
   `src/fpga/build_all.bat`. One from the command line:
   `quartus_sh --flow compile AtariG1 -c AtariG1_Hydra` (in `src/fpga`).
2. `python tools/make_release.py` (picks up `src/fpga/output_files/<revision>.rbf`;
   `--cores AtariG1_Hydra` for one game, `--zip` for zips), or pocket_packager with
   `pocket_release.json`.
3. ROM files from the MAME zips (`pitfight.zip`, `hydra.zip`):
   `python tools/pocket_rom_pack.py --all mra --zips <MAME roms folder> --release release`,
   or `--mra "mra/Hydra.mra"` for one set.
4. Copy `Cores`, `Platforms` and `Assets` from `release/` onto the root of the Pocket's SD card.
   The Pit Fighter core keeps the earlier port's names, so its folders and `.rom` files carry over:
   copy over them.
5. On the Pocket: openFPGA, Arcade, the game, then its `.rom` file.

ROMs are not included. The packer checks each image's md5 against the MRA.

## Building ROM files with Pocket ROM Builder

The `.rom` files can also be built with Pocket ROM Builder, `pocket_rom_builder_gui.py` in
`tools/pocket_rom_builder` (its readme is in the same folder), a version made for this core: it lists
only the Atari G1 MRAs and writes the core's file layout. Point it at the `mra` folder and your MAME
zips, and set the output folder to the SD card's root: the files go to `Assets/atari_g1/common`.

## Controls

**Pit Fighter:** d-pad = move, A Punch, B Kick, X Jump, Start, Select = coin, L = pause.
Controllers 1 to 3 on the dock are players 1 to 3.

**Core Settings:** Service Mode (the test switch; the game restarts), Color Palette (Original or
MAME), Pause when menu open, and Reset. The EEPROM (high scores) is saved when the core is quit.

## Credits and license

The core is Gm0rk's Atari G1 core, GPL-3.0-or-later (`LICENSE`); MAME's Atari G1 drivers by Aaron
Giles are its reference (no MAME code is compiled in). fx68k (Jorge Cwik), T65 (Daniel Wallner and
others), JT51 and JT6295 (Jose Tejada) keep the licenses in their own file headers. `src/fpga/apf/`
and `core_bridge_cmd.v` are Analogue's openFPGA framework from the core template, under the license
in their own file headers. No ROM data is included.
