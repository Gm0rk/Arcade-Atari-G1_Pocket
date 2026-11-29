# --------------------------------------------------------------------------
#
# timing_paths.tcl - list the worst timing paths of the last compilation
#
# Run after every compilation by post_flow.tcl. By hand, from this folder
# (src/fpga) and without recompiling:
#   quartus_sta -t timing_paths.tcl AtariG1_PitFight
#   quartus_sta -t timing_paths.tcl AtariG1_Hydra
# (quartus_sta is in the Quartus bin64 folder, e.g.
#  C:\intelFPGA_lite\18.1\quartus\bin64\quartus_sta.exe)
#
# Writes output_files/<revision>.paths.txt: for each slow corner, the 100
# worst setup paths of every clock in summary, then the worst path to each
# clk_sys and clk_ram endpoint (one per endpoint, up to 1000, so one block
# cannot fill the list), the 10 worst paths of each in full; then, at all four
# corners, the 20 worst hold paths, and the SDRAM pins' worst setup and hold
# paths in full.
# Adapted from the T-Unit Pocket port's timing_paths.tcl.
#
# --------------------------------------------------------------------------

set project  "AtariG1"
set revision "AtariG1_PitFight"
if {[info exists quartus(args)] && [llength $quartus(args)] >= 1} {
	set revision [lindex $quartus(args) 0]
}
set out_file "output_files/$revision.paths.txt"
set clk_sys {ic|mp1|mf_pllg1_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}
set clk_ram {ic|mp1|mf_pllg1_inst|altera_pll_i|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}

project_open $project -revision $revision
create_timing_netlist
read_sdc
update_timing_netlist

file delete -force $out_file

proc heading {text} {
	global out_file
	set fh [open $out_file a]
	puts $fh "\n===== $text ====="
	close $fh
}

foreach_in_collection oc [get_available_operating_conditions] {
	set oc_name $oc
	catch {set oc_name [get_operating_conditions_info -display_name $oc]}
	if {![string match -nocase "*slow*" $oc_name]} {
		continue
	}
	set_operating_conditions $oc
	update_timing_netlist

	heading "$oc_name: 100 worst setup paths of every clock"
	foreach_in_collection clk [all_clocks] {
		set name [get_clock_info -name $clk]
		report_timing -setup -to_clock $name -npaths 100 -detail summary -file $out_file -append
	}
	foreach {label clk} [list "clk_sys" $clk_sys "clk_ram" $clk_ram] {
		heading "$oc_name: $label, the worst path to each endpoint (up to 1000 endpoints)"
		report_timing -setup -to_clock $clk -npaths 1000 -nworst 1 -detail summary -file $out_file -append
		heading "$oc_name: $label, the 10 worst setup paths in full"
		report_timing -setup -to_clock $clk -npaths 10 -detail full_path -file $out_file -append
	}
}

foreach_in_collection oc [get_available_operating_conditions] {
	set oc_name $oc
	catch {set oc_name [get_operating_conditions_info -display_name $oc]}
	set_operating_conditions $oc
	update_timing_netlist
	heading "$oc_name: the 20 worst hold paths"
	report_timing -hold -npaths 20 -detail summary -file $out_file -append
	foreach chk {setup hold} {
		heading "$oc_name: SDRAM read data (from dram_dq), the 3 worst $chk paths in full"
		report_timing -$chk -from [get_ports {dram_dq[*]}] -npaths 3 -detail full_path -file $out_file -append
		heading "$oc_name: SDRAM outputs (to dram_*), the 3 worst $chk paths in full"
		report_timing -$chk -to [get_ports {dram_a[*] dram_ba[*] dram_dqm[*] dram_ras_n dram_cas_n dram_we_n dram_dq[*] dram_cke}] \
			-npaths 3 -detail full_path -file $out_file -append
	}
}

delete_timing_netlist
project_close
puts "timing_paths.tcl: wrote $out_file"
