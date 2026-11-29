# Simulation results (v0.2.1, 2026-11-28)

Everything here runs without Quartus: Verilator 5.020 (lint and the system simulation), GHDL 4.1
(turns T65's VHDL into Verilog for Verilator: `sim_pocket/sys/fix_t65.py` patches two things its
output gets wrong), binutils-m68k (assembles the 68000 test program), Python 3.

## Lint (`sim_pocket/lint/lint_top.sh [hydra]`)

The whole Pocket top level, `core_top.v` down, with each game's macro. Stubs stand in for Altera's
`altsyncram`, `altera_pll` and `mf_datatable` (`sim_pocket/lint/stubs/`).

| Revision | Errors | Warnings | Where |
|---|---|---|---|
| `AtariG1_PitFight` | 0 | 133 | Analogue's `core_bridge_cmd.v` 37, fx68k 39, unchanged G1 video RTL 22, JT51/JT6295 12, the SDRAM self-test and controller 9 (widths), `core_top.v` 9 (the template's own code and synchronisers) |
| `AtariG1_Hydra` | 0 | 135 | the same, and 2 in `g1_top.sv` (Hydra's ADC widths) |

None in `rtl/pocket/`.

## System simulation (`sim_pocket/sys/run.sh <pitfight|hydra>`)

`tb_sys.sv` is the Pocket around `core_top`: the APF bridge driven as the host does it (a 32-bit
write as 8 bytes over the 2-bit SPI at 74.25 MHz, so at most one word every 28 or more bridge clocks),
the host's command sequence (reset exit, data slot writes, slots complete, run, the save read back at
the end), Core Settings writes, and models of the SDRAM (`sdram_chip.sv`, AS4C32M16MSA-6 at
114.5 MHz) and SRAM (`sram_chip.sv`, AS6C2016-55) that check the datasheet timing. It reads every
frame from the video output into `.ppm` files and checks each frame's size.

The ROM file is a real `G1P1` file (`make_test_rom.py`): the header with the game's configuration
bytes, and an image whose 68000 program area holds `test68k.s` in place of the game. The other words
of the image are a pattern the SDRAM self-test checks (all of them with `FULL=1`; only the first 4 KB
of each 64 KB without it, the rest of the file not sent, which keeps a run to half a minute).

The 68000 program (both games; the result word $600D at $FFFFE0):

| Test | |
|---|---|
| 1 | SRAM half ($FF8000-$FFFFFF): 256 words of a pattern written, then read back |
| 2 | SRAM half: byte writes and reads, both lanes |
| 3 | the stack in the SRAM (SSP $FFFFF0): a subroutine call, a push and a pop; the stack pointer back where it started |
| 4 | M10K half ($FF0000-$FF7FFF): 256 words of a rotating pattern; a long either side of the boundary with the SRAM half |
| 5 | EEPROM: through its unlock latch; reads back the save loaded through the bridge (byte 2 = $77) and writes bytes 0-1 for the read-back at the end |
| 6 | Pit Fighter: the RLE CHECKSUM command's write-back into object RAM (the M10K half's port A), copied to $FFA000 for the testbench to compare with the image's sums |
| 7 | IN0 and IN1 against the testbench's controller |
| 7b | Hydra: the ADC, channel 0 (yoke X, centre) = $80, channel 2 (pedal, released) = $00 |

| Run | Result |
|---|---|
| `run.sh pitfight` | PASS: test program $600D at 43.9 ms; self-test PASSED at capture setting S4 (measured); RLE checksums 0-15 compared; Core Settings > Reset at 115.8 ms, the game restarted and passed again; Status Boxes frame drawn; save read back through the bridge as expected (2,048 bytes, bytes 0-1 written by the game); 64 frames, all 336 x 240 |
| `run.sh hydra` | PASS: the same without the checksum test, with the ADC test; $600D at 37.3 ms |
| `ROMGAME=hydra run.sh pitfight --expect-refused` | PASS: the Hydra ROM file on the Pit Fighter bitstream; the board stayed in reset (Status Boxes row 2, box 14) |
| `FULL=1 run.sh pitfight --gap 32` | PASS: all 935,296 words of the 3.7 MB file at 431 ns a word (the bridge's top rate) |
| `FULL=1 run.sh pitfight --gap 28` | PASS: the same at 377 ns a word (10.6 MB/s, above the bridge's rate); sent in 352.9 ms; the FIFO never held more than one word; the self-test read back the whole image |

In every run:

| Check | Result |
|---|---|
| SDRAM: first command 288.1 us after configuration (the controller's power-up wait; the datasheet asks 200 us) | ok |
| SDRAM: both mode registers loaded; tRCD, tRC, tRAS, tRFC, tRP/tWR, tMRD; bank state; commands only with CKE high | 0 violations (full run: 12.4 million commands) |
| SDRAM: refresh, longest gap 790 clocks of 114.5 MHz (limit 894: 8,192 rows in 64 ms) | ok |
| SRAM: address held 5 clocks before the data is taken (tAA 55 ns), WE width (tWP 45 ns), address and data steady while WE is low, no bus contention | 0 violations |
| Loader FIFO overflow | 0 |
| Frames: every line 336 pixels, every frame 240 lines (the switches in and out of reset included) | 0 wrong |

The loader stores a bridge word in 18.8 clk_sys (328 ns), measured over the full run.

## Packer and release (`python3 sim_pocket/pack/pack_check.py`)

Builds made-up MAME zips whose files have the CRCs the MRAs ask for (CRC-forged random data), packs
every MRA with `tools/pocket_rom_pack.py` and with `tools/g1_rom_format.py` (the pocket_packager
plug-in), compares the two byte for byte, checks each file's header (`G1P1`, length, the nine
configuration bytes against the MRA's), then lays out the release with `tools/make_release.py` and
checks it against Analogue's limits (name lengths, platform ids, 8 input mappings, 16 interact
entries, the picture sizes) and its zips.

PASS: 13 of 13 MRAs, 2 cores (`Gm0rk.AtariG1_PitFight`, `Gm0rk.AtariG1_Hydra`), 2 zips. The md5
check is off for the made-up data; on real zips it is on.

## Video output timing (`python3 sim_pocket/video_check/check_video.py`)

From a VCD of `core_top`'s video pins: no edge of `video_rgb_clock` within 15 ns of a change of
`video_rgb`, `video_de`, `video_hs` or `video_vs` (0 of 1,432 pixels); `video_rgb_clock` high 4
clk_sys of 8; `video_rgb_clock_90` midway between.

## Audio averager (v0.2.1)

The pipelined 48 kHz averager in `core_top.v` against v0.2.0's single-clock one (fed the same
sample a clock later, as the new one registers it first), in Icarus Verilog: 3,006 periods of
random, full-scale positive, full-scale negative and quiet audio; every period's output identical
(1,472 of them saturated), each 2 clocks later than the old one's.

## Not covered

A Quartus compile (fit, timing, the PLL's real parameters, the I/O registers); the Pocket's real
board delays (the SDRAM model returns data on a fixed edge; the self-test picks the capture point on
the hardware); the real games (no MAME zips here); sound output; the host's real timing (the
testbench's is from Analogue's documentation and the T-Unit port's simulation).
