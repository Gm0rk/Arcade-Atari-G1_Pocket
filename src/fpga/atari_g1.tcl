# --------------------------------------------------------------------------
#
# atari_g1.tcl - Atari G1 for the Analogue Pocket: everything the revisions
# share (device, sources, compiler settings, the SDRAM and SRAM pins' I/O
# registers)
#
# Sourced by each game's revision .qsf, which only picks the game:
#   AtariG1_Hydra.qsf     VERILOG_MACRO G1_GAME_HYDRA=1
#   AtariG1_PitFight.qsf  VERILOG_MACRO G1_GAME_PITFIGHT=1
# Change a setting here and it changes for every game. Do not add files
# through the Quartus IDE: it writes them into the current revision's .qsf
# only; add them here.
#
# Paths are relative to src/fpga (the project's folder); rtl/ is two up.
#
# --------------------------------------------------------------------------

# ---- device and top level (the openFPGA template's) ----
set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name DEVICE 5CEBA4F23C8
set_global_assignment -name DEVICE_FILTER_PACKAGE FBGA
set_global_assignment -name DEVICE_FILTER_PIN_COUNT 484
set_global_assignment -name DEVICE_FILTER_SPEED_GRADE 8
set_global_assignment -name TOP_LEVEL_ENTITY apf_top
set_global_assignment -name LAST_QUARTUS_VERSION "18.1.0 Lite Edition"

set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name PRE_FLOW_SCRIPT_FILE "quartus_sh:apf/build_id_gen.tcl"
# after a compilation that reached the timing analysis: the worst timing paths ->
# output_files/<revision>.paths.txt (post_flow.tcl runs timing_paths.tcl)
set_global_assignment -name POST_FLOW_SCRIPT_FILE "quartus_sh:post_flow.tcl"
set_global_assignment -name SMART_RECOMPILE ON
set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL

set_global_assignment -name MIN_CORE_JUNCTION_TEMP 0
set_global_assignment -name MAX_CORE_JUNCTION_TEMP 85
set_global_assignment -name TIMING_ANALYZER_MULTICORNER_ANALYSIS ON

set_global_assignment -name ERROR_CHECK_FREQUENCY_DIVISOR 256
set_global_assignment -name STRATIXV_CONFIGURATION_SCHEME "PASSIVE SERIAL"
set_global_assignment -name CRC_ERROR_OPEN_DRAIN ON
set_global_assignment -name ACTIVE_SERIAL_CLOCK FREQ_100MHZ
set_global_assignment -name ENABLE_OCT_DONE OFF
set_global_assignment -name USE_CONFIGURATION_DEVICE ON
set_global_assignment -name GENERATE_RBF_FILE ON
set_global_assignment -name ENABLE_SIGNALTAP OFF
set_global_assignment -name POWER_PRESET_COOLING_SOLUTION "23 MM HEAT SINK WITH 200 LFPM AIRFLOW"
set_global_assignment -name POWER_BOARD_THERMAL_MODEL "NONE (CONSERVATIVE)"
set_global_assignment -name OUTPUT_IO_TIMING_NEAR_END_VMEAS "HALF VCCIO" -rise
set_global_assignment -name OUTPUT_IO_TIMING_NEAR_END_VMEAS "HALF VCCIO" -fall
set_global_assignment -name OUTPUT_IO_TIMING_FAR_END_VMEAS "HALF SIGNAL SWING" -rise
set_global_assignment -name OUTPUT_IO_TIMING_FAR_END_VMEAS "HALF SIGNAL SWING" -fall

# ---- pins (Analogue's template) ----
source pocket_pins.tcl

# ---- compiler settings ----
# Speed, as the MiSTer core compiles: the G1 uses well under half the Pocket's
# logic (the earlier Pit Fighter port: 7,463 of 18,480 ALMs), so there is room
# for retiming and duplication. If a build ever fails to fit, the T-Unit port's
# area settings are the fallback (docs/POCKET_PORT.md, "Quartus settings").
set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"
set_global_assignment -name OPTIMIZATION_TECHNIQUE SPEED
set_global_assignment -name SAFE_STATE_MACHINE OFF
set_global_assignment -name SYNTH_PROTECT_SDC_CONSTRAINT ON
set_global_assignment -name PRE_MAPPING_RESYNTHESIS ON
set_global_assignment -name MUX_RESTRUCTURE ON
set_global_assignment -name ADV_NETLIST_OPT_SYNTH_WYSIWYG_REMAP ON
set_global_assignment -name SYNTH_GATED_CLOCK_CONVERSION ON
set_global_assignment -name FITTER_EFFORT "STANDARD FIT"
set_global_assignment -name FINAL_PLACEMENT_OPTIMIZATION ALWAYS
set_global_assignment -name ROUTER_CLOCKING_TOPOLOGY_ANALYSIS ON
set_global_assignment -name ECO_OPTIMIZE_TIMING ON
set_global_assignment -name PERIPHERY_TO_CORE_PLACEMENT_AND_ROUTING_OPTIMIZATION ON
set_global_assignment -name PHYSICAL_SYNTHESIS_COMBO_LOGIC ON
set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION ON
set_global_assignment -name PHYSICAL_SYNTHESIS_REGISTER_RETIMING ON
set_global_assignment -name PHYSICAL_SYNTHESIS_ASYNCHRONOUS_SIGNAL_PIPELINING ON
set_global_assignment -name ROUTER_LCELL_INSERTION_AND_LOGIC_DUPLICATION ON
set_global_assignment -name SEED 1

# Every RAM goes to M10K, so a real shortage is a Fitter error. With this on,
# synthesis stops inferring block RAM once its own count says the device is
# full, and its count is above the Fitter's: the earlier Pit Fighter port's
# second compile built three of the palette's four copies from registers
# (20,528 registers, 109 % of the ALMs) without a message.
set_global_assignment -name SYNTH_RESOURCE_AWARE_INFERENCE_FOR_BLOCK_RAM OFF

# ---- SDRAM pins: the controller's registers in the I/O cells (as sys.tcl on
# the MiSTer), so the pin timing does not depend on placement ----
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_a[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_ba[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_dqm[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_ras_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_cas_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_we_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_cke
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to dram_dq[*]
set_instance_assignment -name FAST_OUTPUT_ENABLE_REGISTER ON -to dram_dq[*]
set_instance_assignment -name FAST_INPUT_REGISTER ON -to dram_dq[*]
# (no synchronous clear or load on the controller's registers, so the pin ones can
# go into the I/O cells: the MiSTer's sys.tcl does this for SDRAM_*, and its .qsf
# for dq_oe; here for the whole controller, which also covers cmd, dqm and cke)
set_instance_assignment -name ALLOW_SYNCH_CTRL_USAGE OFF -to *|sdram:u_sdram|*

# ---- SRAM pins (rtl/pocket/g1_sram.sv): the same ----
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_a[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_oe_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_we_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_ub_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_lb_n
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to sram_dq[*]
set_instance_assignment -name FAST_OUTPUT_ENABLE_REGISTER ON -to sram_dq[*]
set_instance_assignment -name FAST_INPUT_REGISTER ON -to sram_dq[*]
set_instance_assignment -name ALLOW_SYNCH_CTRL_USAGE OFF -to *|g1_sram:u_sram|*

# ---- sources ----
# Analogue's framework and the Pocket top level
set_global_assignment -name QIP_FILE apf/apf.qip
set_global_assignment -name VERILOG_FILE core/core_top.v
set_global_assignment -name VERILOG_FILE core/core_bridge_cmd.v
set_global_assignment -name VERILOG_FILE core/mf_pllg1.v
# core/core_constraints.sdc is read by apf/apf_constraints.sdc (after derive_pll_clocks)

# the G1 (rtl/, the MiSTer core's build 165 with the Pocket changes in docs/POCKET_PORT.md)
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/g1_pkg.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/cpu/g1_addr_decode.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/cpu/g1_slapstic.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_adc0809.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_audio_fade.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_ce.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_cpu_timing.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_eeprom.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_hydra_controls.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_mainram.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_pause.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_rom_cache.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_top.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/board/g1_watchdog.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_alpha.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_mixer.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_pal_decode.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_palette.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_playfield.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_scroll.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_video.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/g1_video_timing.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_checksum.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_decode.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_fb.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_objram.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_prescan.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_render.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_scaler.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/video/mob/g1_rle_sort.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/jsa2/g1_jsa2.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/jsa2/g1_sound_comm.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/mem/g1_sdram_arb.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/mem/g1_sdram_iface.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/mem/g1_sdram_selftest.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/mem/sdram.sv

# third-party cores: fx68k (68000), T65 (6502; T65_Pack first), jt51 (YM2151), jt6295 (OKI6295)
set_global_assignment -name QIP_FILE ../../rtl/fx68k/fx68k.qip
set_global_assignment -name VHDL_FILE ../../rtl/t65/T65_Pack.vhd
set_global_assignment -name VHDL_FILE ../../rtl/t65/T65_ALU.vhd
set_global_assignment -name VHDL_FILE ../../rtl/t65/T65_MCode.vhd
set_global_assignment -name VHDL_FILE ../../rtl/t65/T65.vhd
set_global_assignment -name QIP_FILE ../../rtl/jt51/hdl/jt51.qip
set_global_assignment -name QIP_FILE ../../rtl/jt6295/hdl/jt6295.qip

# the Pocket glue (rtl/pocket/)
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/pocket/g1_pocket_dl.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/pocket/pocket_nvram.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/pocket/g1_sram.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/pocket/g1_pocket_status.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../rtl/pocket/g1_pocket.sv

# ---- design partition (the template's) ----
set_global_assignment -name PARTITION_NETLIST_TYPE SOURCE -section_id Top
set_global_assignment -name PARTITION_FITTER_PRESERVATION_LEVEL PLACEMENT_AND_ROUTING -section_id Top
set_global_assignment -name PARTITION_COLOR 16764057 -section_id Top
set_instance_assignment -name PARTITION_HIERARCHY root_partition -to | -section_id Top
