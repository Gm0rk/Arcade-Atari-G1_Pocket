//============================================================================
//  altsyncram - behavioural model for Verilator, Icarus and lint (not part of
//  the core; Quartus supplies the real megafunction)
//
//  Covers what the core instantiates: BIDIR_DUAL_PORT with the same or
//  different widths on the two ports (port B on clock0, or on clock1 with
//  address_reg_b "CLOCK1"), addresses and write data registered at the clock,
//  byte enables, outputs unregistered (q shows the word addressed at the last
//  clock). Same-port read-during-write gives the new data; mixed-port, with
//  one clock, the old data ("OLD_DATA") or, as here for "DONT_CARE", also the
//  old data. Power-up contents zero.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

/* verilator lint_off UNUSEDPARAM */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off WIDTHTRUNC */
module altsyncram #(
	parameter operation_mode                     = "BIDIR_DUAL_PORT",
	parameter intended_device_family             = "Cyclone V",
	parameter lpm_type                           = "altsyncram",
	parameter ram_block_type                     = "M10K",
	parameter width_a                            = 16,
	parameter widthad_a                          = 14,
	parameter numwords_a                         = 16384,
	parameter width_b                            = 16,
	parameter widthad_b                          = 14,
	parameter numwords_b                         = 16384,
	parameter width_byteena_a                    = 1,
	parameter width_byteena_b                    = 1,
	parameter byte_size                          = 8,
	parameter address_reg_b                      = "CLOCK0",
	parameter byteena_reg_b                      = "CLOCK0",
	parameter rdcontrol_reg_b                    = "CLOCK0",
	parameter indata_reg_b                       = "CLOCK0",
	parameter wrcontrol_wraddress_reg_b          = "CLOCK0",
	parameter outdata_reg_a                      = "UNREGISTERED",
	parameter outdata_reg_b                      = "UNREGISTERED",
	parameter outdata_aclr_a                     = "NONE",
	parameter outdata_aclr_b                     = "NONE",
	parameter clock_enable_input_a               = "BYPASS",
	parameter clock_enable_input_b               = "BYPASS",
	parameter clock_enable_output_a              = "BYPASS",
	parameter clock_enable_output_b              = "BYPASS",
	parameter read_during_write_mode_port_a      = "NEW_DATA_NO_NBE_READ",
	parameter read_during_write_mode_port_b      = "NEW_DATA_NO_NBE_READ",
	parameter read_during_write_mode_mixed_ports = "DONT_CARE",
	parameter power_up_uninitialized             = "FALSE"
)
(
	input                          clock0,
	input                          clock1,
	input      [widthad_a-1:0]     address_a,
	input      [width_a-1:0]       data_a,
	input      [width_byteena_a-1:0] byteena_a,
	input                          wren_a,
	output     [width_a-1:0]       q_a,
	input      [widthad_b-1:0]     address_b,
	input      [width_b-1:0]       data_b,
	input      [width_byteena_b-1:0] byteena_b,
	input                          wren_b,
	output     [width_b-1:0]       q_b
);
	// storage in units of the narrower port
	localparam W    = (width_a < width_b) ? width_a : width_b;
	localparam RA   = width_a / W;                 // units per port A word
	localparam RB   = width_b / W;
	localparam N    = numwords_a * RA;

	reg [W-1:0] mem [0:N-1];
	integer i;
	initial for (i = 0; i < N; i = i + 1) mem[i] = {W{1'b0}};

	wire clk_b = (address_reg_b == "CLOCK1") ? clock1 : clock0;

	reg [width_a-1:0] qa_r;
	reg [width_b-1:0] qb_r;
	integer u, b;

	// port A
	always @(posedge clock0) begin
		// read first (old data), then write; same-port new data below
		for (u = 0; u < RA; u = u + 1)
			qa_r[u*W +: W] <= mem[address_a*RA + u];
		if (wren_a) begin
			for (b = 0; b < width_a; b = b + 1)
				if (byteena_a[(b / byte_size) % width_byteena_a] || width_byteena_a == 1) begin
					mem[address_a*RA + b / W][b % W] <= data_a[b];
					qa_r[b] <= data_a[b];
				end
		end
	end

	// port B
	always @(posedge clk_b) begin
		for (u = 0; u < RB; u = u + 1)
			qb_r[u*W +: W] <= mem[address_b*RB + u];
		if (wren_b) begin
			for (b = 0; b < width_b; b = b + 1)
				if (byteena_b[(b / byte_size) % width_byteena_b] || width_byteena_b == 1) begin
					mem[address_b*RB + b / W][b % W] <= data_b[b];
					qb_r[b] <= data_b[b];
				end
		end
	end

	assign q_a = qa_r;
	assign q_b = qb_r;
endmodule
