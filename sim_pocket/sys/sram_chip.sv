//============================================================================
//  SRAM chip model for the system simulation (not part of the core)
//
//  The Pocket's SRAM (AS6C2016-55: 128 K x 16, 55 ns), on clk_sys edges
//  (17.46 ns). The controller's pins come from registers, so they change just
//  after an edge; the model looks at them on each edge.
//
//  Read: the model drives the word addressed while OE is low and WE high,
//  but only once the address has been there 3 edges and OE low 2 (that is, a
//  sample taken 5 clocks after the address went out, 87 ns, sees the word; at
//  4 clocks, 70 ns, it would see $BEEF): tAA 55 ns and tOE 25 ns, with the
//  pins' and the board's delays.
//  Write: at the edge WE is seen high again, the bytes UB/LB select take the
//  data. Checks: WE low for at least 3 clocks (tWP 45 ns), the address and
//  UB/LB steady from a clock before WE fell until WE rose, the controller
//  driving the data bus while WE is low, never both driving at once.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module sram_chip
(
	input             clk,
	input      [16:0] a,
	input             oe_n,
	input             we_n,
	input             ub_n,
	input             lb_n,
	input      [15:0] dq_o,
	input             dq_oe,
	output reg [15:0] dq_i = 16'hFFFF,
	output reg [31:0] n_viol = 0
);

reg [15:0] mem [0:131071] /* verilator public */;
integer i;
initial for (i = 0; i < 131072; i = i + 1) mem[i] = 16'h5555;   // not zero: the core must clear it

reg [16:0] a_q = 0;
reg        we_q = 1'b1, oe_q = 1'b1, ub_q = 1'b1, lb_q = 1'b1;
reg  [3:0] a_age = 0, oe_age = 0, we_low = 0;
reg        a_moved_in_wr = 1'b0;
int unsigned n_rd = 0, n_wr = 0, v_wp = 0, v_addr = 0, v_data = 0, v_bus = 0;

task automatic chk(input bit bad, inout int unsigned n, input string what);
	if (bad) begin
		if (n < 3) $display("sram_chip: %s (address %05x)", what, a);
		n = n + 1;
		n_viol = n_viol + 1;
	end
endtask

always @(posedge clk) begin
	a_q  <= a;  we_q <= we_n;  oe_q <= oe_n;  ub_q <= ub_n;  lb_q <= lb_n;
	a_age  <= (a != a_q) ? 4'd0 : (a_age  == 4'd15 ? 4'd15 : a_age + 4'd1);
	oe_age <= oe_n       ? 4'd0 : (oe_age == 4'd15 ? 4'd15 : oe_age + 4'd1);

	// read
	if (!oe_n && we_n) begin
		dq_i <= (a == a_q && a_age >= 4'd2 && oe_age >= 4'd1) ? mem[a] : 16'hBEEF;
		if (dq_oe) chk(1, v_bus, "the controller and the SRAM both drive the data bus");
	end else
		dq_i <= 16'h0000;                 // not driven

	// write
	if (!we_n) begin
		we_low <= we_low + 4'd1;
		if (we_q) begin          // WE just fell: the address must have been there a clock already
			chk(a != a_q || ub_n != ub_q || lb_n != lb_q, v_addr, "address or byte selects changed as WE fell");
			a_moved_in_wr <= 1'b0;
		end else if (a != a_q || ub_n != ub_q || lb_n != lb_q)
			a_moved_in_wr <= 1'b1;
		chk(!dq_oe, v_data, "WE low with the data bus not driven");
		chk(!oe_n, v_bus, "WE and OE low together");
	end
	else if (!we_q) begin        // WE rose: the write
		n_wr = n_wr + 1;
		chk(we_low < 4'd3, v_wp, "WE low under 3 clocks (tWP 45 ns)");
		chk(a_moved_in_wr || a != a_q, v_addr, "address moved during the write");
		if (!ub_q) mem[a_q][15:8] <= dq_o[15:8];
		if (!lb_q) mem[a_q][7:0]  <= dq_o[7:0];
		we_low <= 4'd0;
	end
end

always @(posedge clk) if (!oe_n && oe_q) n_rd = n_rd + 1;

final
	$display("sram_chip: %0d reads, %0d writes; violations: WE width %0d, address %0d, data %0d, bus %0d",
	         n_rd, n_wr, v_wp, v_addr, v_data, v_bus);

endmodule
