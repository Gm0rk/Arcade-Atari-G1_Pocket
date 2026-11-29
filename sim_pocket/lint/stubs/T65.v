// T65 - lint stand-in for the VHDL 6502 (rtl/t65/T65.vhd), ports only (not part of the core)
/* verilator lint_off UNUSEDSIGNAL */
module T65 (
	input  [1:0]  Mode,
	input         BCD_en,
	input         Res_n,
	input         Enable,
	input         Clk,
	input         Rdy,
	input         Abort_n,
	input         IRQ_n,
	input         NMI_n,
	input         SO_n,
	output        R_W_n,
	output        Sync,
	output        EF,
	output        MF,
	output        XF,
	output        ML_n,
	output        VP_n,
	output        VDA,
	output        VPA,
	output [23:0] A,
	input  [7:0]  DI,
	output [7:0]  DO
);
	assign {R_W_n, Sync, EF, MF, XF, ML_n, VP_n, VDA, VPA} = 9'h1FF;
	assign A  = 24'd0;
	assign DO = 8'd0;
endmodule
