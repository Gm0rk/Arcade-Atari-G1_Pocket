#!/bin/bash
# Lint the whole Pocket top level (core_top) with Verilator, one game at a time.
# The Intel primitives Quartus provides (altsyncram, altera_pll), the framework's
# mf_datatable and the VHDL 6502 (T65) get stand-ins from stubs/ so the design
# elaborates.
# Run from anywhere:
#   sim_pocket/lint/lint_top.sh            Pit Fighter (G1_GAME_PITFIGHT)
#   sim_pocket/lint/lint_top.sh hydra      Hydra (G1_GAME_HYDRA)
# 0 "%Error" lines = clean.
cd "$(dirname "$0")/../.."
S=sim_pocket/lint/stubs
DEF="+define+G1_GAME_PITFIGHT=1"
[ "$1" = "hydra" ] && DEF="+define+G1_GAME_HYDRA=1"
# STATUS=1: a debug build, with the Status Boxes
[ -n "$STATUS" ] && DEF="$DEF +define+G1_STATUS_BOXES=1"
verilator --lint-only $DEF -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
  -Wno-PINCONNECTEMPTY -Wno-BLKANDNBLK -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN \
  -Irtl -Irtl/fx68k --top-module core_top \
  $S/altsyncram.v $S/altera_pll.v $S/mf_datatable.v $S/T65.v \
  rtl/g1_pkg.sv \
  rtl/fx68k/fx68k.sv rtl/fx68k/fx68kAlu.sv rtl/fx68k/uaddrPla.sv \
  rtl/cpu/*.sv rtl/board/*.sv rtl/video/*.sv rtl/video/mob/*.sv rtl/jsa2/*.sv rtl/mem/*.sv \
  rtl/jt51/hdl/*.v rtl/jt6295/hdl/*.v \
  rtl/pocket/*.sv \
  src/fpga/core/core_top.v src/fpga/core/core_bridge_cmd.v src/fpga/core/mf_pllg1.v src/fpga/apf/common.v 2>&1
