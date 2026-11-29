//============================================================================
//  SDRAM chip model for the system simulation (not part of the core)
//
//  The Pocket's SDRAM (Alliance AS4C32M16MSA-6BIN, 1.8 V Mobile SDRAM) as
//  rtl/mem/sdram.sv drives it at 114.545 MHz: ACTIVE opens a row, READ and
//  WRITE (always with auto-precharge, one word) read or write one word.
//
//  Read timing: the model sees a command on the clock edge after the
//  controller registers it (the chip's edge N+1) and, CAS latency 3, drives
//  the word from just after edge N+3 to just after edge N+4. The controller
//  issues READ at t4, so the word is on the bus between t7 and t8: the capture
//  settings S0 (t8, rising edge) and S4 (t7.5, falling edge) read it, the
//  other six do not. The boot self-test's sweep has to find one of the two.
//
//  Timing checks, in clocks of 8.730 ns (datasheet figures rounded up):
//    tRCD 18 ns (3), tRC 60 ns (7), tRAS 42 ns (5, ACTIVE to the auto
//    precharge), tRFC 80 ns (10), tRP 18 ns (3), tWR 15 ns (2), tMRD 2,
//    200 us (22,910 clocks) before the first command, both mode registers
//    loaded before the first ACTIVE, refresh at least every 7.8 us (894).
//  Counts are printed at the end.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module sdram_chip
(
	input             clk,
	input      [12:0] a,
	input       [1:0] ba,
	input             nras,
	input             ncas,
	input             nwe,
	input             cke,
	input             dqml,
	input             dqmh,
	input      [15:0] dq_o,          // from the controller
	input             dq_oe,         // the controller drives the bus
	output     [15:0] dq_i,          // what the controller sees
	output reg [31:0] n_viol = 0
);

reg  [15:0] mem [0:(1<<24)-1] /* verilator public */;
reg  [12:0] row [0:3];
wire  [2:0] cmd = {nras, ncas, nwe};

// read pipeline: s1 at the chip's edge, s2 a clock later, then the bus
reg         s1_v = 1'b0, s2_v = 1'b0, drv = 1'b0;
reg  [23:0] s1_a, s2_a;
reg  [15:0] q;
assign dq_i = dq_oe ? dq_o : drv ? q : 16'h0000;    // 0: not driven

localparam integer T_RCD = 3, T_RC = 7, T_RAS = 5, T_RFC = 10, T_RP = 3, T_WR = 2, T_MRD = 2;
localparam integer T_PWR = 22910, T_REFI = 894;

longint unsigned cyc = 0, first_cmd = 0, last_ref = 0, last_mrs = 0, max_ref_gap = 0;
longint unsigned last_act [0:3];
longint unsigned idle_at  [0:3];
bit              open_b   [0:3];
bit any_cmd = 0, mrs = 0, emrs = 0, ref_seen = 0, mrs_seen = 0;
int unsigned n_cmd = 0, n_act = 0, n_rd = 0, n_wr = 0, n_ref = 0, n_bus = 0;
int unsigned v_rcd = 0, v_rc = 0, v_ras = 0, v_rfc = 0, v_idle = 0, v_mrd = 0, v_init = 0, v_pwr = 0, v_open = 0, v_noopen = 0, v_cke = 0;
integer b;
initial for (b = 0; b < 4; b = b + 1) begin last_act[b] = 0; idle_at[b] = 0; open_b[b] = 0; end

task automatic chk(input bit bad, inout int unsigned n, input string what);
	if (bad) begin
		if (n < 3) $display("sdram_chip: %s at clock %0d", what, cyc);
		n = n + 1;
		n_viol = n_viol + 1;
	end
endtask

wire [23:0] word = {ba, row[ba], a[8:0]};

always @(posedge clk) begin
	cyc <= cyc + 1;

	// read pipeline
	drv  <= s2_v;
	q    <= mem[s2_a];
	s2_v <= s1_v;  s2_a <= s1_a;
	s1_v <= 1'b0;
	if (drv && dq_oe) n_bus = n_bus + 1;

	// with CKE low (power-down, and at power-up) the chip ignores the command pins
	if (cmd != 3'b111 && cke) begin
		n_cmd = n_cmd + 1;
		if (!any_cmd) begin
			any_cmd = 1; first_cmd = cyc;
			chk(cyc < T_PWR, v_pwr, "first command before 200 us of clock");
		end
		chk(ref_seen && (cyc - last_ref < T_RFC), v_rfc, "tRFC (command too soon after AUTO REFRESH)");
		chk(mrs_seen && (cyc - last_mrs < T_MRD), v_mrd, "tMRD (command too soon after LOAD MODE)");
	end

	if (cke) case (cmd)
		3'b011: begin                                            // ACTIVE
			n_act = n_act + 1;
			chk(!mrs || !emrs, v_init, "ACTIVE before both mode registers are loaded");
			chk(last_act[ba] != 0 && (cyc - last_act[ba] < T_RC), v_rc, "tRC (ACTIVE to ACTIVE, same bank)");
			chk(cyc < idle_at[ba], v_idle, "ACTIVE to a bank still precharging");
			chk(open_b[ba], v_open, "ACTIVE to an open bank");
			open_b[ba]   = 1;
			last_act[ba] = cyc;
			row[ba]     <= a;
		end
		3'b101, 3'b100: begin                                    // READ, WRITE
			chk(cyc - last_act[ba] < T_RCD, v_rcd, "tRCD (ACTIVE to READ / WRITE)");
			chk(!open_b[ba], v_noopen, "READ / WRITE with no open row");
			chk(!a[10], v_noopen, "READ / WRITE without auto-precharge");
			// auto-precharge after one word: tRAS from the ACTIVE
			chk(cyc + 1 - last_act[ba] < T_RAS, v_ras, "tRAS (ACTIVE to the auto-precharge)");
			open_b[ba] = 0;
			if (cmd == 3'b101) begin
				n_rd = n_rd + 1;
				s1_v <= 1'b1; s1_a <= word;
				idle_at[ba] = cyc + 1 + T_RP;
			end else begin
				n_wr = n_wr + 1;
				if (!dqml) mem[word][7:0]  <= dq_o[7:0];
				if (!dqmh) mem[word][15:8] <= dq_o[15:8];
				idle_at[ba] = cyc + T_WR + T_RP;
			end
		end
		3'b001: begin                                            // AUTO REFRESH
			n_ref = n_ref + 1;
			for (b = 0; b < 4; b = b + 1) chk(cyc < idle_at[b] || open_b[b], v_idle, "AUTO REFRESH with a bank open or precharging");
			if (ref_seen && mrs && emrs && cyc - last_ref > max_ref_gap) max_ref_gap = cyc - last_ref;
			last_ref = cyc; ref_seen = 1;
		end
		3'b000: begin                                            // LOAD MODE: BA 00 mode, BA 10 extended
			for (b = 0; b < 4; b = b + 1) chk(cyc < idle_at[b] || open_b[b], v_idle, "LOAD MODE with a bank open or precharging");
			if (ba == 2'b00) begin
				mrs = 1;
				chk(a[6:4] != 3'd3 || a[2:0] != 3'd0, v_init, "mode register not CL 3, burst 1");
			end
			if (ba == 2'b10) emrs = 1;
			last_mrs = cyc; mrs_seen = 1;
		end
		default: ;
	endcase
end

final begin
	$display("sdram_chip: %0d commands (%0d ACTIVE, %0d READ, %0d WRITE, %0d AUTO REFRESH), first at clock %0d (%.1f us)",
	         n_cmd, n_act, n_rd, n_wr, n_ref, first_cmd, first_cmd * 0.00873);
	$display("sdram_chip: mode register %0s, extended mode register %0s; longest refresh gap %0d clocks (limit %0d)",
	         mrs ? "loaded" : "NOT loaded", emrs ? "loaded" : "NOT loaded", max_ref_gap, T_REFI);
	$display("sdram_chip: violations: tRCD %0d, tRC %0d, tRAS %0d, tRFC %0d, bank not idle %0d, tMRD %0d, init %0d, power-up %0d, open %0d, no open row %0d, CKE %0d, bus contention %0d",
	         v_rcd, v_rc, v_ras, v_rfc, v_idle, v_mrd, v_init, v_pwr, v_open, v_noopen, v_cke, n_bus);
end

endmodule
