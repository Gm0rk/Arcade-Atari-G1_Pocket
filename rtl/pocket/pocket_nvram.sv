//============================================================================
//  Atari G1 for the Analogue Pocket
//  pocket_nvram.sv -- the EEPROM save slot and the Core Settings, on the
//  Pocket's bridge (clk_74a)
//
//  Adapted from the T-Unit Pocket port's pocket_nvram.sv.
//
//  Save slot (data.json, id SLOT_ID, nonvolatile, at 0x20000000): the Pocket
//  writes the save file into the EEPROM through the bridge when the core
//  starts and reads it back when the core is quit, the Pocket sleeps or
//  powers off. The EEPROM (rtl/board/g1_eeprom.sv) has a port on this clock,
//  32 bits wide: bridge word n is EEPROM bytes 4n..4n+3, big-endian, as the
//  Pocket sends a file. The file is the 2,048 bytes in order (as MiSTer's
//  .nvm, so a MiSTer save can be copied over).
//
//  Bridge reads are buffered (Analogue's bus page): the word the Pocket takes
//  during a read is the one the core fetched at the previous read strobe, so
//  the read data is latched on bridge_rd, as core_bridge_cmd does (the T-Unit
//  port's v0.1.10 finding). The EEPROM takes the address straight from the
//  bridge and its output is ready long before the strobe.
//
//  Size table: the Pocket saves as many bytes as the slot's entry in the
//  data slot ID/size table says, which is the loaded size. This module finds
//  the entry with SLOT_ID and keeps its size at SLOT_SIZE, so a save is
//  written even when none was loaded. If no entry has SLOT_ID after a pass
//  over all 32, it writes one at SLOT_INDEX (the slot's place in data.json).
//
//  Core Settings (interact.json), at 0x40000000 + 4n, any write:
//    n = 0  Service Mode     the board's test switch (on while ticked); a
//                            change also resets the game (the games read the
//                            switch at boot), see reset_pulse
//    n = 1  Color Palette    0 Original, 1 MAME
//    n = 2  Pause when menu open
//    n = 3  Reset            any write resets the game (action)
//    n = 4  Analog Sensitivity (Hydra)  0 Medium, 1 High, 2 Low
//    n = 5  Status Boxes     the bring-up status panel (rtl/pocket/g1_pocket_status.sv)
//  Reads of the same addresses return the settings.
//  reset_tgl toggles on a Reset write and on a Service Mode change; the
//  board's side turns a toggle into a 1 ms reset.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module pocket_nvram
#(
	parameter  [7:0] NV_HI      = 8'h20,          // save slot at 0x20000000
	parameter [15:0] SLOT_ID    = 16'd1,          // the save slot's id in data.json
	parameter  [4:0] SLOT_INDEX = 5'd1,           // and its place there (0 is the ROM)
	parameter [31:0] SLOT_SIZE  = 32'h0000_0800,  // 2 KB
	parameter  [7:0] SET_HI     = 8'h40           // Core Settings at 0x40000000
)
(
	input             clk,                        // the bridge's clock

	input      [31:0] bridge_addr,
	input             bridge_rd,
	input             bridge_wr,
	input      [31:0] bridge_wr_data,
	output reg [31:0] rd_data = 32'd0,            // bridge read data for 0x20xxxxxx and 0x40xxxxxx

	// the EEPROM's bridge port (g1_eeprom, through g1_top), clocked by clk
	output      [8:0] nv_addr,
	output            nv_we,
	output     [31:0] nv_din,
	input      [31:0] nv_dout,

	// data slot ID/size table (core_bridge_cmd's datatable port A)
	output reg  [9:0] dt_addr = 10'd0,
	output reg        dt_wren = 1'b0,
	output reg [31:0] dt_data = 32'd0,
	input      [31:0] dt_q,

	// settings, in this clock (the board side synchronises them)
	output reg        svc_test   = 1'b0,
	output reg        pal_mame   = 1'b0,
	output reg        pause_menu = 1'b0,
	output reg  [1:0] sens       = 2'd0,
	output reg        status_box = 1'b0,
	output reg        reset_tgl  = 1'b0
);

// ---- save slot data ----
wire nv_range = (bridge_addr[31:24] == NV_HI) && (bridge_addr[23:11] == 13'd0);

assign nv_addr = bridge_addr[10:2];
assign nv_we   = bridge_wr && nv_range;
assign nv_din  = bridge_wr_data;

// ---- settings ----
wire set_range = (bridge_addr[31:24] == SET_HI) && (bridge_addr[23:5] == 19'd0);

reg [31:0] set_q;
always @(*) begin
	case (bridge_addr[4:2])
		3'd0:    set_q = {31'd0, svc_test};
		3'd1:    set_q = {31'd0, pal_mame};
		3'd2:    set_q = {31'd0, pause_menu};
		3'd4:    set_q = {30'd0, sens};
		3'd5:    set_q = {31'd0, status_box};
		default: set_q = 32'd0;
	endcase
end

// read data for the next read (buffered reads)
always @(posedge clk)
	if (bridge_rd)
		rd_data <= (bridge_addr[31:24] == SET_HI) ? set_q : nv_dout;

always @(posedge clk)
	if (bridge_wr && set_range)
		case (bridge_addr[4:2])
			3'd0: begin
				if (svc_test != (bridge_wr_data != 32'd0)) reset_tgl <= ~reset_tgl;
				svc_test <= (bridge_wr_data != 32'd0);
			end
			3'd1: pal_mame   <= (bridge_wr_data != 32'd0);
			3'd2: pause_menu <= (bridge_wr_data != 32'd0);
			3'd3: reset_tgl  <= ~reset_tgl;
			3'd4: sens       <= (bridge_wr_data[1:0] == 2'd3) ? 2'd2 : bridge_wr_data[1:0];
			3'd5: status_box <= (bridge_wr_data != 32'd0);
			default: ;
		endcase

// ---- size table: find SLOT_ID's entry (word 2i: id in 15:0, word 2i+1: size) ----
localparam [2:0] T_ID = 3'd0, T_SIZE = 3'd1, T_NEXT = 3'd2, T_ADD = 3'd3, T_RESTART = 3'd4;

reg  [4:0] t_i     = 5'd0;                     // entry 0-31
reg  [2:0] t_st    = T_ID;
reg  [1:0] t_wait  = 2'd2;                     // the table's q lags its address by 2 clocks
reg        t_found = 1'b0;                     // SLOT_ID seen in this pass

always @(posedge clk) begin
	dt_wren <= 1'b0;
	if (t_wait != 2'd0)
		t_wait <= t_wait - 2'd1;
	else
		case (t_st)
			T_ID: begin
				// dt_addr = 2 * t_i was set 3 clocks ago
				if (dt_q[15:0] == SLOT_ID) begin
					t_found <= 1'b1;
					dt_addr <= {4'd0, t_i, 1'b1};
					t_st    <= T_SIZE;
					t_wait  <= 2'd2;
				end
				else
					t_st <= T_NEXT;
			end
			T_SIZE: begin
				if (dt_q != SLOT_SIZE) begin
					dt_data <= SLOT_SIZE;
					dt_wren <= 1'b1;                   // at dt_addr = 2 * t_i + 1
				end
				t_st <= T_NEXT;
			end
			T_NEXT: begin
				if (t_i == 5'd31) begin
					t_i     <= 5'd0;
					t_found <= 1'b0;
					if (!t_found) begin
						// no entry for the save slot: write its id at its data.json place
						dt_addr <= {4'd0, SLOT_INDEX, 1'b0};
						dt_data <= {16'd0, SLOT_ID};
						dt_wren <= 1'b1;
						t_st    <= T_ADD;
					end
					else
						t_st <= T_RESTART;
				end
				else begin
					t_i     <= t_i + 5'd1;
					dt_addr <= {4'd0, t_i + 5'd1, 1'b0};
					t_st    <= T_ID;
					t_wait  <= 2'd2;
				end
			end
			T_ADD: begin
				// and its size
				dt_addr <= {4'd0, SLOT_INDEX, 1'b1};
				dt_data <= SLOT_SIZE;
				dt_wren <= 1'b1;
				t_st    <= T_RESTART;
			end
			default: begin
				dt_addr <= 10'd0;
				t_st    <= T_ID;
				t_wait  <= 2'd2;
			end
		endcase
end

endmodule
