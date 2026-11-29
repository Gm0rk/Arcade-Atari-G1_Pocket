# Arcade-Atari-G1 for the Analogue Pocket (openFPGA)

A port of Gm0rk's MiSTer Atari G1 core (build 165) to the Analogue Pocket, built on the openFPGA
core template and laid out as the T-Unit Pocket port: one Pocket core per game, each with its own
name, platform, button labels and Core Settings, and **one Quartus revision per game**, so each
game's bitstream is built on its own: **Pit Fighter** (rev 1-9, Japan rev 3, the bootleg) and
**Hydra** (and its two prototypes).

> **Status: v0.2.1. Not run on a Pocket yet.** v0.2.0's Pit Fighter build fits (40 % of the ALMs,
> 283 of 308 M10K) and missed timing in one place, the audio averager (0.3 ns at slow 0 C); v0.2.1
> pipelines it (not compiled). Both games' top levels lint clean, and a whole-system Verilator
> simulation of each passes: the ROM file and the save through the bridge, the SDRAM's power-up and
> boot self-test, a 68000 test program over the SRAM, the block RAM, the EEPROM and the inputs, and
> Core Settings (`docs/SIM_RESULTS.md`). Read `docs/POCKET_PORT.md` first.

## Layout

| | |
|---|---|
| `core.json`, `data.json`, `video.json`, `audio.json`, `input.json`, `interact.json`, `variants.json`, `info.txt` | openFPGA definition files (`make_release.py` writes `core.json`, `input.json` and `interact.json` for each game) |
| `dist/` | `games.json` (one entry per game core: name, platform, bitstream, button labels, Core Settings), platform pictures, the icon |
| `src/fpga/` | Quartus project `AtariG1.qpf` (revisions `AtariG1_PitFight` and `AtariG1_Hydra`), `atari_g1.tcl` (the settings and files both share), `core/core_top.v`, the PLL, the SDC, Analogue's `apf/`, `build_all.bat`/`.sh`, `clean.bat` |
| `rtl/` | the G1 core's RTL (MiSTer build 165; seven files changed for the Pocket, listed in `docs/POCKET_PORT.md`) |
| `rtl/pocket/` | the Pocket glue: the system wrapper, the ROM loader, work RAM in the SRAM, the save slot and Core Settings, Status Boxes |
| `tools/` | `make_release.py` (each game's core for the SD card), `pocket_rom_pack.py` (MRA + MAME zip -> `.rom`), `g1_rom_format.py` (the same for pocket_packager), `make_images.py`, `rbf_reverse.py` |
| `pocket_release.json` | the release profile for pocket_packager |
| `sim_pocket/` | lint, the whole-system simulation, the packer and release checks, the video timing check |
| `mra/` | the MRAs (used by the packer) |
| `docs/` | `POCKET_PORT.md` (design, memory, clocks, Status Boxes, what to check), `SIM_RESULTS.md` |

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

ROM zips are not included. The packer checks each image's md5 against the MRA.

## Controls

**Pit Fighter:** d-pad = move, A Punch, B Kick, X Jump, Start, Select = coin, L = pause.
Controllers 1 to 3 on the dock are players 1 to 3.

**Hydra:** d-pad (or a dock pad's left stick) = the yoke, A Left Trigger, B Right Trigger,
X Left Thumb, Y Right Thumb, L Boost, R or Start = pedal (it starts a game), Select = coin;
a dock pad's right stick up or right trigger = analog pedal, its L2 = pause.

**Core Settings:** Service Mode (the test switch; the game restarts), Color Palette (Original or
MAME), Pause when menu open, Reset, Analog Sensitivity (Hydra), Status Boxes (a status panel for a
black screen: `docs/POCKET_PORT.md`, "Status Boxes"). The EEPROM (high scores, operator settings,
Hydra's calibration) is saved per ROM file when the core is quit.

## Credits and licence

The core is Gm0rk's Atari G1 core, GPL-3.0-or-later (`LICENSE`); MAME's Atari G1 drivers by Aaron
Giles are its reference (no MAME code is compiled in). fx68k (Jorge Cwik), T65 (Daniel Wallner and
others), JT51 and JT6295 (Jose Tejada) keep the licences in their own file headers. `src/fpga/apf/`
and `core_bridge_cmd.v` are Analogue's openFPGA framework from the core template, under the licence
in their own file headers. No ROM data is included.
