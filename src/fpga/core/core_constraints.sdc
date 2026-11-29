#
# Atari G1 for the Analogue Pocket: user core constraints
#
# Read by apf/apf_constraints.sdc after derive_pll_clocks (do not list it in
# the .qsf too: it would be read twice).
#
# Clocks: clk_74a (the bridge), and from one PLL (core/mf_pllg1.v):
#   general[0]  clk_sys     57.272727 MHz   the board
#   general[1]  clk_ram    114.545454 MHz   the SDRAM controller (2 x clk_sys,
#                                            phase aligned: the crossing is synchronous)
#   general[2]  clk_ram_ps 114.545454 MHz   6002 ps later, to the SDRAM's clock pin
# Everything that crosses between clk_74a and the PLL's clocks goes through the
# ROM loader's asynchronous FIFO (Gray pointers), two-flop synchronisers, the
# EEPROM's dual-clock RAM, the audio toggle, or is static (the ROM header's
# configuration, a menu setting), so the PLL's outputs are a group of their own.
#
# Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
#

# (braced: an unbraced [n] would be a Tcl command substitution)
set clk_sys  {ic|mp1|mf_pllg1_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}
set clk_ram  {ic|mp1|mf_pllg1_inst|altera_pll_i|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}
set clk_rps  {ic|mp1|mf_pllg1_inst|altera_pll_i|general[2].gpll~PLL_OUTPUT_COUNTER|divclk}

proc g1_count {collection} {
	if {[catch {get_collection_size $collection} count]} {
		return -1
	}
	return $count
}

# Clocks made in logic. video_rgb_clock (vclk, 7.16 MHz) and video_rgb_clock_90
# (vclk_d[1]) clock the framework's video output DDIO registers; the data reach
# those registers from clk_sys two clk_sys cycles after vclk rises (core_top.v),
# so they are stable for two clk_sys cycles around both of its edges by
# construction. The I2S MCLK (12.288 MHz) and SCLK (3.072 MHz) are divided from
# clk_74a; the sample enters their domain through a synchronised toggle. All
# four are declared so the analyser sees them, in groups of their own (as in
# the T-Unit port).
create_clock -name vid_clk   -period 139.683 [get_registers {core_top:ic|vclk}]
create_clock -name vid_clk90 -period 139.683 [get_registers {core_top:ic|vclk_d[1]}]
create_clock -name aud_mclk  -period  81.380 [get_registers {core_top:ic|audgen_mclk}]
create_clock -name aud_sclk  -period 325.521 [get_registers {core_top:ic|aud_mclk_divider[1]}]

# The SDRAM's clock pin: PLL output 2, as on the MiSTer (the MiSTer core's
# SDRAM_CLK_pin). -source names an internal PLL node.
create_generated_clock -name SDRAM_CLK_pin -source [get_pins $clk_rps] [get_ports {dram_clk}]

set_clock_groups -asynchronous \
 -group { bridge_spiclk } \
 -group { clk_74a } \
 -group { clk_74b } \
 -group [list $clk_sys $clk_ram $clk_rps SDRAM_CLK_pin] \
 -group { vid_clk } \
 -group { vid_clk90 } \
 -group { aud_mclk } \
 -group { aud_sclk }

# ---------------------------------------------------------------------------
# SDRAM pins. The chip is the Pocket's Alliance AS4C32M16MSA-6BIN (1.8 V
# Mobile SDRAM), at CAS latency 3: data out tAC 5.5 ns max after its clock
# edge, held tOH 2.5 ns min; command, address, DQM and data in need 2.0 ns
# setup and 1.0 ns hold. 0.2 ns is allowed for each of the clock and data
# traces (the T-Unit port's figures for the same chip).
# ---------------------------------------------------------------------------
set sdram_out {dram_a[*] dram_ba[*] dram_dqm[*] dram_ras_n dram_cas_n dram_we_n dram_dq[*] dram_cke}
set_output_delay -clock SDRAM_CLK_pin -max [expr {2.0 + 0.2}]  [get_ports $sdram_out]
set_output_delay -clock SDRAM_CLK_pin -min [expr {-1.0 - 0.2}] [get_ports $sdram_out]

set_input_delay  -clock SDRAM_CLK_pin -max [expr {5.5 + 0.2 + 0.2}] [get_ports {dram_dq[*]}]
set_input_delay  -clock SDRAM_CLK_pin -min 2.5                      [get_ports {dram_dq[*]}]

# Read capture, as the MiSTer core's Arcade-Atari-G1.sdc. The controller
# (rtl/mem/sdram.sv) samples a word one or two clocks after the SDRAM clock
# edge that launched it, at a point the boot self-test picks from eight
# (rd_phase, rd_half). The falling-edge capture (dq_negedge, in the I/O cell:
# settings S4-S7) is checked two clocks out, with the hold check left on the
# edge a one-cycle path has (so the Fitter adds no input delay chains to "fix"
# a hold that is not real). The rising-edge capture (S0-S3) cannot be checked
# at any one cycle count and is a false path: the self-test measures it.
set g1_rd_src [get_clocks -nowarn SDRAM_CLK_pin]
set g1_rd_dst [get_clocks -nowarn $clk_ram]
if {[g1_count $g1_rd_src] == 0 || [g1_count $g1_rd_dst] == 0} {
	puts "WARNING (core_constraints.sdc): SDRAM_CLK_pin or clk_ram not found -- the SDRAM read capture exceptions are skipped"
} else {
	set_multicycle_path -setup -end 2 -from $g1_rd_src -fall_to $g1_rd_dst
	set_multicycle_path -hold  -end 1 -from $g1_rd_src -fall_to $g1_rd_dst
	set_false_path -from $g1_rd_src -rise_to $g1_rd_dst
}

# The capture setting comes from clk_sys and changes only between accesses;
# sdram.sv registers it on clk_ram (rd_phase_q, rd_half_q).
set_false_path -to [get_registers {*u_sdram|rd_phase_q*}]
set_false_path -to [get_registers {*u_sdram|rd_half_q*}]

# ---------------------------------------------------------------------------
# SRAM pins (rtl/pocket/g1_sram.sv): every pin is registered in its I/O cell
# (FAST_*_REGISTER in the .qsf) and the controller spaces its strobes by whole
# clk_sys cycles (address 1 clock before WE, WE 3 clocks, data read 5 clocks
# after the address), so the timing holds by construction.
# ---------------------------------------------------------------------------
set_false_path -to   [get_ports {sram_a[*] sram_dq[*] sram_oe_n sram_we_n sram_ub_n sram_lb_n}]
set_false_path -from [get_ports {sram_dq[*]}]

# ---------------------------------------------------------------------------
# Multicycle paths, as the MiSTer core's: logic that advances only on a clock
# enable has several clk_sys clocks to settle.
# ---------------------------------------------------------------------------
# 68000 (fx68k): ce_cpu_p1/p2 are 2 clk_sys cycles apart
if {[g1_count [get_registers -nowarn {*u_board|u_cpu|*}]] > 0} {
	set_multicycle_path -from [get_registers {*u_board|u_cpu|*}] -to [get_registers {*u_board|u_cpu|*}] -setup -end 2
	set_multicycle_path -from [get_registers {*u_board|u_cpu|*}] -to [get_registers {*u_board|u_cpu|*}] -hold  -end 1
}
# JSA II 6502 at 1.79 MHz: 32 clk_sys cycles per enable, 8 claimed
if {[g1_count [get_registers -nowarn {*u_jsa2|u_cpu|*}]] > 0} {
	set_multicycle_path -from [get_registers {*u_jsa2|u_cpu|*}] -to [get_registers {*u_jsa2|u_cpu|*}] -setup -end 8
	set_multicycle_path -from [get_registers {*u_jsa2|u_cpu|*}] -to [get_registers {*u_jsa2|u_cpu|*}] -hold  -end 7
}
# RLE scaler: its divider and multiplier run once per object
if {[g1_count [get_registers -nowarn {*u_rle|u_scaler|*}]] > 0} {
	set_multicycle_path -from [get_registers {*u_rle|u_scaler|*}] -to [get_registers {*u_rle|u_scaler|*}] -setup -end 2
	set_multicycle_path -from [get_registers {*u_rle|u_scaler|*}] -to [get_registers {*u_rle|u_scaler|*}] -hold  -end 1
}

# ---------------------------------------------------------------------------
# Static configuration: the ROM header's bytes and image length, latched once
# during the load (the MiSTer's u_loader|cfg_bytes false path).
# ---------------------------------------------------------------------------
if {[g1_count [get_registers -nowarn {*rom_dl|cfg*}]] > 0} {
	set_false_path -from [get_registers {*rom_dl|cfg*}]
}
if {[g1_count [get_registers -nowarn {*rom_dl|img_len*}]] > 0} {
	set_false_path -from [get_registers {*rom_dl|img_len*}]
}
