#!/bin/bash
# System simulation of the G1 Pocket core (Verilator): the ROM file and a save
# through the bridge, the SDRAM self-test, a 68000 test program, Core Settings,
# the save read back. sim_pocket/sys/run.sh [hydra|pitfight] [harness options]
# Needs verilator, ghdl (for the 6502, converted from VHDL once), and
# m68k-linux-gnu-as/ld/objcopy (binutils-m68k-linux-gnu) for the test program.
set -e
cd "$(dirname "$0")"
GAME=${1:-pitfight}; shift || true
ROOT=../..
OBJ=obj_$GAME
# FULL=1: the whole ROM file through the bridge and the self-test over the whole
# image, as on a Pocket (a few minutes); otherwise the zero runs are skipped and
# the self-test reads the first 32 KB (about half a minute)
SELFTEST="+define+G1_SIM_SELFTEST_END=25'h8000"; FULLARG=""
if [ -n "$FULL" ]; then OBJ=obj_${GAME}_full; SELFTEST=""; FULLARG=full; fi
# STATUS=1: a debug build, with the Status Boxes (production has none)
SB=0; if [ -n "$STATUS" ]; then SB=1; OBJ=${OBJ}_status; fi
mkdir -p $OBJ
# the JSA II's 6502 (rtl/t65, VHDL) as Verilog, for Verilator
if [ ! -f T65_sim.v ]; then
  mkdir -p t65_work
  (cd t65_work && ghdl -a --std=08 -fsynopsys ../$ROOT/rtl/t65/T65_Pack.vhd ../$ROOT/rtl/t65/T65_ALU.vhd \
     ../$ROOT/rtl/t65/T65_MCode.vhd ../$ROOT/rtl/t65/T65.vhd 2>/dev/null &&
   ghdl --synth --std=08 -fsynopsys --out=verilog T65 > ../T65_sim.v 2>/dev/null)
  rm -rf t65_work
  python3 fix_t65.py T65_sim.v
fi
# the 68000 test program and the ROM file
m68k-linux-gnu-as -m68000 -o $OBJ/test68k.o test68k.s
m68k-linux-gnu-ld -Ttext=0 -e 0x400 -o $OBJ/test68k.elf $OBJ/test68k.o
m68k-linux-gnu-objcopy -O binary $OBJ/test68k.elf $OBJ/test68k.bin
# ROMGAME: the ROM file of another game than the bitstream's (with --expect-refused)
python3 make_test_rom.py $OBJ/test68k.bin ${ROMGAME:-$GAME} $OBJ/test.rom $OBJ/expect.hex $OBJ/words.txt $FULLARG
G=1; [ "$GAME" = "hydra" ] && G=0
if [ ! -x $OBJ/Vtb_sys ] || [ -n "$REBUILD" ]; then
verilator --cc --exe --build -j 2 -O3 --x-assign fast --x-initial unique -Wno-fatal -Wno-lint -Wno-style \
  -Wno-BLKANDNBLK -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD -Wno-INITIALDLY \
  +define+SDRAM_SIM +define+SRAM_SIM $SELFTEST \
  -GGAME=$G -GSTATUS_BOXES=$SB --top-module tb_sys --Mdir $OBJ -I$ROOT/rtl -I$ROOT/rtl/fx68k \
  ../lint/stubs/altsyncram.v T65_sim.v \
  $ROOT/rtl/g1_pkg.sv $ROOT/rtl/fx68k/fx68k.sv $ROOT/rtl/fx68k/fx68kAlu.sv $ROOT/rtl/fx68k/uaddrPla.sv \
  $ROOT/rtl/cpu/*.sv $ROOT/rtl/board/*.sv $ROOT/rtl/video/*.sv $ROOT/rtl/video/mob/*.sv $ROOT/rtl/jsa2/*.sv $ROOT/rtl/mem/*.sv \
  $ROOT/rtl/jt51/hdl/*.v $ROOT/rtl/jt6295/hdl/*.v $ROOT/rtl/pocket/*.sv \
  sdram_chip.sv sram_chip.sv tb_sys.sv sim_main.cpp > $OBJ/build.log 2>&1 || { tail -30 $OBJ/build.log; exit 1; }
fi
cd $OBJ && cp ../../../rtl/fx68k/*.mem . && ./Vtb_sys "$@"
