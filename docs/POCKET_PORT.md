# Atari G1 for the Analogue Pocket: port notes

Status: **v0.2.1 (2026-11-28). Not run on a Pocket yet.** v0.2.0's Pit Fighter revision fits
(7,310 ALMs, 283 of 308 M10K) and missed timing in one place, the 48 kHz audio averager in
`core_top.v` (clk_sys by 0.297 ns at slow 0 C); v0.2.1 pipelines it (not compiled). Both games'
bitstreams lint clean, and a whole-system simulation of each (the ROM file and the save through the
bridge, the SDRAM self-test, a 68000 test program, Core Settings) passes against models of the
Pocket's SDRAM and SRAM that check their datasheet timing. Read "Verification" for what that does
and does not cover.

## Scope

A port of the Arcade-Atari-G1 MiSTer core (build 165, 2026-11-14) to the Pocket, laid out as the
T-Unit Pocket port: one Quartus project, **one revision (bitstream) per game**, and one Pocket core per
game, each with its own name, platform, button labels and Core Settings.

| Pocket core | Platform (list entry, Assets, Saves) | Quartus revision | Bitstream | Game id |
|---|---|---|---|---|
| `Gm0rk.AtariG1_PitFight` | `atari_g1` (Pit Fighter) | `AtariG1_PitFight` | `output_files/AtariG1_PitFight.rbf` | 1 |
| `Gm0rk.AtariG1_Hydra` | `atari_g1_hydra` (Hydra) | `AtariG1_Hydra` | `output_files/AtariG1_Hydra.rbf` | 0 |

Every set of a game runs on that game's core (Pit Fighter rev 1-9, Japan rev 3, the bootleg; Hydra and
its two prototypes). The game id and the ADC flag are fixed by the revision whatever the ROM header
says, so synthesis drops the other game's paths: Hydra's yoke, pedal and ADC0809 in the Pit Fighter
bitstream; Pit Fighter's RLE CHECKSUM command, its object-order field and its second and third
players' inputs in the Hydra one. A core refuses the other game's ROM file (the board stays in
reset; Status Boxes row 2, box 14). Everything else in the header (Slapstic type and window, the
motion-object clip window, the playfield offset) is the set's own, as in its MRA.

This replaces the earlier Pit Fighter-only attempt (v0.1.0, "AtariG1_PitFight", update 9, whose
board never started on a Pocket because the file it was given had no header). Pit Fighter keeps that
attempt's names (core `Gm0rk.AtariG1_PitFight`, platform `atari_g1`, the `G1P1` ROM file), so its
SD card folders and ROM files carry over. Its lessons are built in: the colour is zero outside DE,
only header words 0-4 are decoded, RAMs are kept out of registers.

Left out (MiSTer framework features): the OSD, CRT Adjust, the scandoubler and HQ2x, aspect ratio
options. Kept: the whole board, the JSA II sound board, the boot SDRAM self-test that picks the read
capture point, the board's bus timing, pause, the colour palette option, Service Menu, Hydra's
analog sensitivity.

## Building one game or all of them

`src/fpga/AtariG1.qpf` has one revision per game. Each revision's `.qsf` only sets its game's macro
and sources the shared settings:

| File | What is in it |
|---|---|
| `AtariG1_PitFight.qsf` | `VERILOG_MACRO "G1_GAME_PITFIGHT=1"`, `source atari_g1.tcl` |
| `AtariG1_Hydra.qsf` | `VERILOG_MACRO "G1_GAME_HYDRA=1"`, `source atari_g1.tcl` |
| `atari_g1.tcl` | device, top level, compiler settings, the SDRAM and SRAM pins' I/O registers, every source file |
| `pocket_pins.tcl` | Analogue's template pin assignments, unchanged (sourced by `atari_g1.tcl`) |

`core/core_top.v` turns the macro into `g1_pocket`'s `GAME` parameter. A setting or a file changed in
`atari_g1.tcl` changes for every game, so the revisions cannot drift apart (the T-Unit port keeps two
full `.qsf` files that must be kept in step by hand).

- In Quartus: open `AtariG1.qpf`, pick the revision (Project > Revisions, or the revision box in the
  toolbar), compile.
- Command line, one game: `quartus_sh --flow compile AtariG1 -c AtariG1_Hydra` (in `src/fpga`).
- Both: `src/fpga/build_all.bat` (Windows) or `build_all.sh`.
- After a compile that reaches timing analysis, `post_flow.tcl` writes
  `output_files/<revision>.paths.txt` (worst setup paths of every clock, the worst path to each
  clk_sys and clk_ram endpoint, hold paths, the SDRAM pins in full; `timing_paths.tcl`). By hand:
  `quartus_sta -t timing_paths.tcl AtariG1_Hydra`.

Do not add files through the Quartus IDE: it writes them into the current revision's `.qsf` only.

## What it is made of

```
src/fpga/AtariG1.qpf                the project: revisions AtariG1_Hydra, AtariG1_PitFight
src/fpga/AtariG1_<game>.qsf         a revision: its game's macro, then atari_g1.tcl
src/fpga/atari_g1.tcl               shared settings and sources; pocket_pins.tcl, the pins
src/fpga/core/core_top.v            Pocket top: PLL, bridge, data slots, Core Settings, video/audio out
src/fpga/core/mf_pllg1.v            clk_sys 57.272727, clk_ram 114.545454, SDRAM clock (6002 ps)
src/fpga/core/core_constraints.sdc
src/fpga/post_flow.tcl, timing_paths.tcl, build_all.bat/.sh, clean.bat
rtl/pocket/g1_pocket.sv             the G1 system: the MiSTer's Arcade-Atari-G1.sv without the framework
rtl/pocket/g1_pocket_dl.sv          ROM slot: bridge -> async FIFO -> SDRAM (the arbiter's loader port)
rtl/pocket/g1_sram.sv               work RAM $FF8000-$FFFFFF in the Pocket's SRAM
rtl/pocket/pocket_nvram.sv          save slot (the EEPROM's bridge port), Core Settings, slot size table
rtl/pocket/g1_pocket_status.sv      Status Boxes
rtl/ ...                            the MiSTer core's RTL, build 165 (changes below)
dist/games.json                     one entry per game core: name, platform, bitstream, buttons, settings
tools/pocket_rom_pack.py            MRA + MAME zip -> .rom for data slot 0
tools/g1_rom_format.py              the same file from pocket_packager (its ROM format plug-in)
tools/make_release.py               SD card layout per game (+ bit-reversed bitstream, + zips, + pocket_release.json)
tools/make_images.py                platform pictures (marquee or text) and the icon
tools/rbf_reverse.py                .rbf -> bitstream.rbf_r
sim_pocket/                         lint, system simulation, packer and release checks, video output check
```

`src/fpga/apf/` and `src/fpga/core/core_bridge_cmd.v` are Analogue's, from the core template,
unchanged.

### Changes to the MiSTer RTL

| File | Change |
|---|---|
| `rtl/board/g1_mainram.sv` | Lower half ($FF0000-$FF7FFF) only: one explicit true dual-port altsyncram, 32 M10K (port A the 68000 and the RLE checksum write-back, port B the video side; mixed-port old data). The MiSTer's inferred RAM returns old data on port A, which an M10K cannot do in true dual-port mode, so Quartus would build two copies |
| `rtl/board/g1_top.sv` | `xram_*` port for the upper half (SRAM): a read there waits through the ROM path's DTACK hold; a write is taken at its first data strobe and does not hold DTACK. EEPROM save port on the bridge clock |
| `rtl/board/g1_eeprom.sv` | Four true dual-port M10K banks (one per byte of a bridge word): port A the 68000, port B the bridge (`nv_clk`). Filled with $FF once at power-up |
| `rtl/mem/sdram.sv` | Mobile SDRAM: 286 us power-up wait (CKE high for its last 256 clocks), extended mode register loaded, 10-clock refresh slot, `init_done`; `cmd` and `cke` power up as DESELECT and low; `SDRAM_SIM` split bus for simulation only |
| `rtl/mem/g1_sdram_iface.sv` | `init_done` passed through; `SDRAM_SIM` |
| `rtl/video/mob/g1_rle_fb.sv` | `max_depth = 2048` on the two frame buffers: 79 M10K each instead of 100 |
| `rtl/jsa2/g1_jsa2.sv` | Mixer: the YM volume product and the OKI term registered (one clock more audio latency, the same samples) |
| removed | `mem/g1_rom_loader.sv` (ioctl), `video/g1_crt_osd.sv`, `debug/`, `pll*` |

Everything else in `rtl/` is byte-identical to build 165.

## Memory (M10K)

The Pocket's FPGA (5CEBA4F23C8) has 308 M10K. The MiSTer build uses 509 of the DE10-Nano's 553; its
largest users are the motion-object frame buffers (200: Quartus slices them 8192 x 1) and work RAM
(96: a CPU copy of all 64 KB and a video copy of the lower half).

| | MiSTer | Pocket |
|---|---|---|
| $FF0000-$FF7FFF (objects, tiles, scroll, work RAM) | CPU copy + video copy, 64 | true dual port, 32 |
| $FF8000-$FFFFFF (work RAM, the stack) | CPU copy, 32 | the Pocket's SRAM, 0 |
| Frame buffers | 2 x 100 | 2 x 79 (`max_depth` 2048) |

Expected total about 285 (from the earlier Pit Fighter port's compile, which used the same layout:
frame buffers 158, work RAM 32, RLE prescan table 16, ROM cache 12, JSA II RAM 8, SDRAM self-test 8,
palette 8, EEPROM 4, fx68k ROMs 6, RLE sort 7, object snapshot 7, JT51/JT6295 11, the rest
(checksums, line buffers, loader FIFO) about 10). The Hydra bitstream has no checksum table.

`SYNTH_RESOURCE_AWARE_INFERENCE_FOR_BLOCK_RAM OFF` (`atari_g1.tcl`): with it on, synthesis stops
inferring block RAM once its own count says the device is full, and its count is above the Fitter's;
the earlier port's second compile built three of the palette's four copies from registers (109 % of
the ALMs) without a message. Off, a real shortage is a Fitter error.

### Upper work RAM in the SRAM (`g1_sram.sv`)

The Pocket's SRAM (AS6C2016-55, 128 K x 16, 55 ns) holds the 16 K words at $FF8000-$FFFFFF: the
68000's stack and variables; the video side never reads them. Reads: address and OE out on the edge
the read cycle starts, the pins taken 5 clocks later (87 ns), the word with `have` a clock after: 7
clocks from the start of the bus cycle, where the board's RAM wait states put DTACK at 8 or more, so
a read normally costs no extra wait. Writes: taken into a one-word buffer on the cycle's first data
strobe (DTACK not held), then 5 clocks: address, UB/LB and data, WE low 3 clocks (52 ns, tWP 45 ns),
WE high with address and data held. One idle clock between a write and a read (bus turnaround). The
RAM is cleared once at power-up (1.4 ms), as the MiSTer's block RAM starts at zero; the game's resets
leave it alone, as on the board. The pin registers are in the I/O cells (`FAST_*_REGISTER`), so the
timing holds by construction; the SDC false-paths the pins.

## Clocks

One PLL from `clk_74a`: clk_sys 57.272727 MHz (the board's 14.318 MHz x 4: 630/11 MHz), clk_ram
114.545454 MHz (2 x clk_sys, phase aligned: the SDRAM handshake is synchronous, as on the MiSTer), and
the SDRAM clock pin, 6002 ps after clk_ram (the MiSTer's 6052 ps is not a legal setting here: the
steps are 181.8 ps, an eighth of the 687.3 MHz VCO period; 33 steps). The VCO multiplier is
fractional. All the board's clock enables (pixel 7.159 MHz, 68000 phases, YM, 6502, OKI) are the
MiSTer's.

The SDC groups the PLL's outputs apart from clk_74a, the bridge clock and the clocks made in logic
(video, I2S); carries the MiSTer core's multicycle paths (fx68k 2, T65 8, RLE scaler 2) and SDRAM
read-capture exceptions; uses the Pocket SDRAM's own datasheet figures for the pin delays (the T-Unit
port's); and false-paths the SRAM pins and the ROM header's static configuration.

## SDRAM

The Pocket's SDRAM is a 64 MB 1.8 V Mobile SDRAM (Alliance AS4C32M16MSA-6BIN); the G1 uses 3.7 MB of
it with the MiSTer's map (columns 0-511). The controller is the MiSTer's with the changes above. The
boot self-test is kept: it reads the image back, measures the eight read-capture settings over 4,096
words and uses the best, so the Pocket's own board delays are measured, not guessed. If it fails on a
Pocket (Status Boxes row 1, box 12 dark), the SDRAM clock phase in `mf_pllg1.v` (6002 ps, in steps of
181.8 ps) is the first knob.

The host may send the data slots as soon as the core reports Boot, and the bridge cannot be held off,
so `status_boot_done` and `status_setup_done` wait for the controller's `init_done` (288 us after the
PLL locks).

## Data slots

| Slot | File | Bridge address | |
|---|---|---|---|
| 0 | `.rom` from `tools/pocket_rom_pack.py`, or pocket_packager with `tools/g1_rom_format.py` | 0x10000000 | required |
| 1 | `.sav`: the EEPROM, 2,048 bytes in order (as MiSTer's `.nvm`) | 0x20000000 | nonvolatile; parameters 0x24: named after the ROM file, filled with $FF when there is none |

**ROM file.** 4 KB header of 32-bit big-endian words: `G1P1` (0x47315031), the image length, the
MRA's nine configuration bytes (index 1) from bit 31 of word 2, zeros; then the image (index 0,
0x390600 bytes for every set), 3,741,184 bytes in all. Only words 0-4 are decoded. The packer is a port
of Main_MiSTer's MRA assembly (the T-Unit port's, which matched the MiSTer's own tooling byte for byte)
and checks the image's md5 against the MRA.

**Loader** (`g1_pocket_dl.sv`). The bridge's writes go through a 256-word asynchronous FIFO into
clk_sys and into the SDRAM through the arbiter's loader port, with the MiSTer loader's handshake, so
the SDRAM self-test and the RLE checksum see the same stream of words. A fetch stage and a store stage
overlap, so a 4-byte bridge word is stored in 18.8 clk_sys (328 ns, measured in simulation), a quarter
faster than the bridge can send one (each bridge write is 8 bytes of address and data over its 2-bit
SPI at 74.25 MHz: at least 431 ns). The first version took 408 ns, too close: a simulated sustained
10.6 MB/s overran it.

**Save.** The host writes slot 1 into the EEPROM through its bridge port at start, and reads it back
at quit, sleep or power-off. `pocket_nvram.sv` keeps the slot's entry in the size table at 2 KB, so a
save is written even when none was loaded (the T-Unit port's scheme).

## Core Settings (`interact.json`, at 0x40000000)

| Address | Setting | |
|---|---|---|
| +0x00 | Service Mode | the test switch; a change restarts the game (both games read it at boot) |
| +0x04 | Color Palette | Original (the game board's colours, the default) or MAME |
| +0x08 | Pause when menu open | holds the game while the Pocket's menu is open |
| +0x0C | Reset | holds the game in reset for 1.1 ms (an action) |
| +0x10 | Analog Sensitivity | Hydra only: Medium (default), High, Low |
| +0x14 | Status Boxes | the status panel over the picture |

Each core shows only its own (`dist/games.json`). The game is released from reset only where its
raster carries on from the black frames sent while it was held (7 clocks after the idle raster wraps
to line 0, dot 0), so the switch in and out of reset never sends the scaler a short frame or line.

## Status Boxes

Five rows of 16 boxes at the top left: green 1, dark red 0, box 0 on the left. On while Core
Settings > Status Boxes is ticked, and by themselves when the board has been held in reset for 3 s
after the host released the core (a load or a boot that never finishes; the Pocket shows its own
screen while it loads the slots, and the self-test takes about 0.6 s after that).

| Box | Row 1: load and reset | Row 2: board (since the last release of reset) |
|---|---|---|
| 0 | PLL locked | boot: work RAM touched |
| 1 | SDRAM out of power-up | boot: IN0 read |
| 2 | ROM slot data received | boot: EEPROM |
| 3 | save slot data received | boot: sound command |
| 4 | host: slots complete | boot: RLE control |
| 5 | ROM header good | boot: IRQ acknowledged |
| 6 | ROM header bad (not `G1P1`) | boot: watchdog kicked |
| 7 | loader FIFO overflowed | boot: palette written |
| 8 | ROM loaded | the watchdog has reset the 68000 |
| 9 | host released the core | unmapped access seen |
| 10 | SRAM cleared | SDRAM capture setting, bit 0 |
| 11 | SDRAM self-test done | capture setting, bit 1 |
| 12 | SDRAM self-test passed | capture setting, bit 2 |
| 13 | board running | self-test found a best setting |
| 14 | 68000 bus cycles in the last frame | the ROM is the other game's (refused) |
| 15 | IRQ acknowledged in the last frame | RLE prescan running |

Row 3: boxes 0-7, A23-A16 of the 68000's address at the start of the frame; 8-15, A23-A16 of the last
bus cycle before a watchdog reset (dark if none). Rows 4 and 5: bits 31-16 and 15-0 of the ROM slot's
first word, most significant on the left; `G1P1` reads 0100 0111 0011 0001 / 0101 0000 0011 0001.

A healthy game: row 1 green but 6 and 7 (and 3 when there is no save file yet); row 2 boxes 0-7
mostly green, 8, 9, 14 and 15 dark, 13 green; row 3's left half green ($FF: work RAM) or mostly dark (ROM), its right half dark.

## Controls

Pit Fighter (players 1-3 on controllers 1-3; player 3's coin goes to the right coin mech, as on the
MiSTer):

| Pocket | Game |
|---|---|
| D-pad | move |
| A / B / X | Punch / Kick / Jump |
| Start / Select | Start / Coin |
| L (or a dock pad's L2) | Pause (toggles) |

Hydra (controller 1):

| Pocket | Game |
|---|---|
| D-pad, or a dock pad's left stick | the yoke (the d-pad ramps it, as the MiSTer core) |
| A / B | Left / Right Trigger (lasers) |
| X / Y | Left Thumb (choose weapon) / Right Thumb (fire it) |
| L | Boost |
| R, Start | Pedal (the pedal starts a game: Hydra has no start button) |
| a dock pad's right stick up, or right analog trigger | Pedal, analog |
| Select | Coin |
| a dock pad's L2 | Pause (toggles) |

The sticks are read only from a docked pad that reports analog support (type 3) and only once a
stick has been seen near its centre, so a pad without sticks cannot hold the yoke at full lock. Slots
holding a keyboard or mouse are ignored. The Pocket's Controls menu shows each game's names
(`input.json`, written per game by `make_release.py`).

## Video and audio

336 x 240 (`video.json`, 4:3) at 7.159 MHz, one pixel per 8 clk_sys. `video_rgb_clock` is high 4
clocks of 8, `video_rgb_clock_90` 2 clocks later; the outputs change 2 clocks after the clock rises, so
they are stable 35 ns either side of both its edges (the T-Unit port's scheme, at 8 clocks instead of
12). HS and VS are one-pixel pulses at the start of the board's syncs (HS comes 368 dots into a line,
VS at its start). The colour is zero outside DE: the scaler reads RGB during blanking as commands.

The board is mono: the JSA II mix is box-averaged over each 48 kHz period (11 periods are exactly
13,125 clk_sys: 1193 or 1194 clocks), scaled by 55/65536 (gain 1.001) and saturated, and sent as I2S
on both channels.

## Quartus settings

Speed settings, as the MiSTer core compiles (high performance effort, speed, retiming, register and
logic duplication), and the template's multicorner analysis: the first compile used 7,310 of 18,480
ALMs (40 %). If a build does not fit, the T-Unit
port's area block is the fallback, in `atari_g1.tcl`:

```
OPTIMIZATION_MODE "AGGRESSIVE AREA", OPTIMIZATION_TECHNIQUE AREA,
PHYSICAL_SYNTHESIS_COMBO_LOGIC OFF, PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION OFF,
PHYSICAL_SYNTHESIS_REGISTER_RETIMING OFF, ROUTER_LCELL_INSERTION_AND_LOGIC_DUPLICATION OFF
```

**First compile (v0.2.0, `AtariG1_PitFight`, Quartus 18.1 Lite, 2026-11-28).** 7,310 of 18,480
ALMs (40 %), 8,377 registers, 283 of 308 M10K (92 %), 9 DSP blocks. The PLL as asked: 57.27 MHz,
114.55 MHz, and the SDRAM clock at 114.55 MHz, 6.002 ns (247.5 degrees). Every SDRAM and SRAM pin's
register is packed into its I/O cell. No unconstrained clocks; the unconstrained ports are the
template's (the bridge's SPI pins and the scaler's), as in the T-Unit port.

Timing: met at every corner but one. Slow 0 C, clk_sys setup: -0.297 ns (TNS -0.817), 5
endpoints, all `aud_hold` in `core_top.v`: the fade's DSP output, the averager's 28-bit add, the x 55
multiply (split over two DSP blocks, the sum being 28 bits) and the saturation in one 17.46 ns clock.
v0.2.1: the sample registered, the sum 27 bits, the multiply and the saturation a clock each (the
result comes 3 clocks after its period closes, against 1193 clocks between results); checked
against the old block over 3,006 periods, saturated ones included: identical. The next worst clk_sys
setup is 2.470 ns (slow 0 C, inside JT51) and 3.099 ns (slow 85 C, the SDRAM read into the arbiter).

| v0.2.0, slack (ns) | Slow 85 C | Slow 0 C | Fast 85 C | Fast 0 C |
|---|---|---|---|---|
| clk_sys setup | 0.392 (audio) | **-0.297** (audio) | 5.570 | 5.896 |
| clk_ram setup | 1.416 | 1.479 | 3.814 | 3.859 |
| SDRAM clock pin setup | 0.979 | 1.150 | 2.248 | 2.370 |
| clk_sys hold | 0.288 | 0.225 | 0.130 | 0.063 |
| clk_ram hold | 0.533 | 0.530 | 0.172 | 0.143 |
| SDRAM clock pin hold | 0.483 | 0.416 | 1.150 | 1.076 |

**Check after each compile:** total M10K and registers (registers in the thousands, not near
100,000: no RAM built from registers); the PLL's three frequencies; the SDRAM and SRAM pin registers
in the I/O cells (Fitter report, "Fitter Netlist Optimizations": "Packed Register" on `dram_*`
and `sram_*`); setup and hold of clk_sys and clk_ram at every corner.

## Verification

Details in `docs/SIM_RESULTS.md`.

| Check | Command | Result |
|---|---|---|
| Lint of the whole top level, each game (Verilator 5.020) | `sim_pocket/lint/lint_top.sh`, `... hydra` | 0 errors; the warnings are in fx68k, JT51/JT6295, the template and unchanged MiSTer RTL |
| System test, each game: ROM file and save through the bridge, SDRAM power-up and self-test, a 68000 program (SRAM half: words, bytes, the stack; M10K half; EEPROM through its lock; inputs; Pit Fighter's RLE checksum write-back; Hydra's ADC), Core Settings > Status Boxes and Reset, the save read back through the bridge, every frame's size | `sim_pocket/sys/run.sh pitfight`, `... hydra` (half a minute each) | PASS |
| The same with every word of the 3.7 MB file at the bridge's top rate (431 ns a word) and at 10.6 MB/s (377 ns), and the self-test over the whole image | `FULL=1 sim_pocket/sys/run.sh pitfight --gap 32` / `--gap 28` (a few minutes) | PASS; the FIFO never held more than one word |
| The other game's ROM file is refused | `ROMGAME=hydra sim_pocket/sys/run.sh pitfight --expect-refused` | PASS |
| SDRAM model (Pocket chip, 114.5 MHz): tRCD, tRC, tRAS, tRFC, tRP/tWR, tMRD, both mode registers, 200 us, refresh interval, CKE | in the system test | 0 violations; first command 288 us; longest refresh gap 790 clocks (limit 894) |
| SRAM model: tAA (5 clocks), WE width, address and data steady, bus contention | in the system test | 0 violations |
| Packer on every MRA (made-up zips with the MRAs' CRCs), the plug-in byte for byte, the release layout and Analogue's limits | `python3 sim_pocket/pack/pack_check.py` | 13 of 13 MRAs, 2 cores |
| Video output timing | `python3 sim_pocket/video_check/check_video.py` | 0 edges within 15 ns of a data change |

Not checked: a Quartus compile (fit, timing, the PLL's parameters); anything on a Pocket; anything with
the real ROMs (no MAME zips here: the games themselves, the packer's md5 against real data, sound);
the Hydra platform id `atari_g1_hydra` showing in the openFPGA list (the earlier port's `pitfight` id
did not show, for a reason never found, while `atari_g1` did).

## Open items, in order

1. Compile both revisions of v0.2.1; send the timing summaries (and `output_files/<revision>.paths.txt`
   if anything fails).
2. Run on a Pocket: picture, sound, controls, Service Mode, the save (quit, reload: a high score or an
   operator setting should survive). If it stays black: a photo with Core Settings > Status Boxes on.
3. If the SDRAM self-test fails (row 1, box 12 dark): the SDRAM clock phase in `mf_pllg1.v`.
4. If Hydra does not show in the openFPGA list: another platform id in `dist/games.json`, then
   `make_release.py` again.
5. The platform pictures: put the marquees in `dist/pitfight_marquee.png` and `dist/hydra_marquee.png`
   and run `tools/make_images.py` (they are text pictures now).

## The earlier Pit Fighter port (v0.1.0, 2026-11-27)

What it found, carried into this version:

- Compiles 1 and 2 did not fit: Quartus built the lower work RAM half twice (its port A returned old
  data, which a true dual-port M10K cannot), the frame buffers took 100 M10K each, and synthesis built
  the palette and the loader FIFO from registers without a message (109 % of the ALMs). Fixed by the
  explicit altsyncram, `max_depth`, and resource-aware RAM inference off.
- Compile 4 missed clk_sys by 0.181 ns at slow 0 C on the JSA II mixer (two DSP multiplies, the sum and
  the saturation in one clock); the register after the first multiply fixed it. Compile 6: 7,463 ALMs,
  286 M10K, 8,591 registers, timing met at every corner (worst setup clk_ram 0.979 ns, clk_sys 3.151 ns,
  the SDRAM clock pin 1.603 ns; worst hold 0.071 ns).
- Pocket run 1, a black screen: the colour went to the scaler during blanking (it reads RGB outside DE
  as commands). Runs 2 and 3: the ROM header was rejected; rows 4-5 read 0x00FFFFFE, the start of the
  image: pocket_packager had been run without the format plug-in, so the file had no header.
- Platform id `pitfight` did not show in any list on a Pocket, though its files were valid; the same
  files under `atari_g1` did.

What is different now: both games, one revision each; the settings one word each at 0x40000000 (they
were bits at 0x50000000), and Service Mode restarts the game by itself; the save read straight from
the EEPROM's second port (no mirror copy); the lower half one altsyncram with byte enables; the SRAM
read sampled at 5 clocks (was 4); Boot reported 288 us after lock (was 572 us); the Status Boxes come
up after 3 s (was 1 s) and row 2 boxes 14-15 are now the refused-ROM and prescan flags (they were the
header's game id). The plug-in is now `tools/g1_rom_format.py` (the T-Unit port's naming,
`tunit_rom_format.py`; it was `pocket_g1_plugin.py`): a pocket_packager profile that names the old
path needs the new one (`pocket_release.json` has it).

## Building and installing

1. Quartus Prime Lite 18.1 (the template's version): open `src/fpga/AtariG1.qpf`, compile revision
   `AtariG1_PitFight` and/or `AtariG1_Hydra` (or `src/fpga/build_all.bat` for both).
2. `python tools/make_release.py` (finds `src/fpga/output_files/<revision>.rbf`; `--cores AtariG1_Hydra`
   for some only; `--zip` for Analogue-style zips). It writes `release/Cores/Gm0rk.<core>/` (the
   definition files made for the game and `bitstream.rbf_r`), `release/Platforms/` and an empty
   `release/Assets/<platform>/common/`. Or pocket_packager with `pocket_release.json` (rewrite it from
   `dist/games.json` with `make_release.py --profile` after changing the table).
3. ROM files from the MAME zips (merged sets: `pitfight.zip`, `hydra.zip`):
   `python tools/pocket_rom_pack.py --all mra --zips <folder with the zips> --release release` (every
   set), or `--mra "mra/Pit Fighter (rev 9).mra"` for one. Each goes to its game's
   `Assets/<platform>/common/<setname>.rom`. A file made by the earlier Pit Fighter port is the same
   format and still works.
4. Copy `Cores`, `Platforms` and `Assets` from `release/` onto the SD card's root.
5. On the Pocket: openFPGA, Arcade, the game, then its `.rom` file. The first start of a game finds
   a blank EEPROM: the game sets it up (Hydra: calibrate the controls in the Switch Test,
   `docs/HYDRA_MANUAL_NOTES.md` of the MiSTer project).
