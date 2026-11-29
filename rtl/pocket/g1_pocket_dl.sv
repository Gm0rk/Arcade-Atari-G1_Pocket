//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_pocket_dl.sv -- ROM file (data slot 0) from the bridge into the SDRAM
//
//  The Pocket host writes a data slot to the core as 32-bit bridge writes
//  (clk_74a, big-endian words, bridge_addr = slot base + byte offset). This
//  module takes the ROM slot's writes into clk_sys through a small
//  asynchronous FIFO and stores them in the SDRAM through the arbiter's loader
//  port, with the handshake the MiSTer core's g1_rom_loader used: address,
//  data and `we` held until `ack` (one clock), `we` low for at least a clock
//  between words. The SDRAM self-test and the RLE checksum snoop that port as
//  on the MiSTer, so they see the same stream of words.
//
//  The slot holds one file made by tools/pocket_rom_pack.py (or pocket_packager
//  with tools/g1_rom_format.py), all words 32-bit big-endian:
//
//    0x0000  header, 4 KB:
//              word 0  "G1P1" (0x47315031)
//              word 1  the image length in bytes (0x390600 for every set)
//              word 2  configuration bytes 0-3 (the MRA's <rom index="1">),
//                      byte 0 in bits 31:24
//              word 3  bytes 4-7
//              word 4  byte 8 in bits 31:24
//              the rest zero
//    0x1000  the image (the MRA's <rom index="0">), stored from SDRAM 0
//
//  The image is the 68000's big-endian layout, so file bytes 2n and 2n+1 make
//  the SDRAM word at byte 2n as {2n, 2n+1}: D15:8 is the even byte, as the
//  MiSTer loader paired them.
//
//  Only header words 0-4 are decoded; the rest of the 4 KB is padding and
//  must not be decoded by low index bits (the T-Unit port's v0.1.6 bug).
//
//  rom_loaded rises once the host has said the data slots are complete
//  (dataslot_allcomplete), the header was good and every word is in the
//  SDRAM. loading is high from a good header to rom_loaded: the SDRAM
//  self-test and the RLE checksum accumulate over it. hdr_bad latches when
//  word 0 is not "G1P1" (a file without the header, for one: the Status
//  boxes show it). first_word is word 0 as received.
//
//  The bridge has no wait signal, so the FIFO must not overflow: it holds 256
//  words, and the SDRAM side stores one (two SDRAM writes) in about 19 clocks
//  of clk_sys, 330 ns, a quarter faster than the bridge can send (below).
//  fifo_overflow latches if it ever does.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module g1_pocket_dl
#(
	parameter [3:0] SLOT_HI = 4'h1               // bridge_addr[31:28] of the slot (0x10000000)
)
(
	// bridge side (clk_74a)
	input             clk_74a,
	input             bridge_wr,
	input      [31:0] bridge_addr,
	input      [31:0] bridge_wr_data,
	input             slots_complete,         // dataslot_allcomplete

	// system side (clk_sys)
	input             clk,
	input             reset,                  // holds the loader idle (not the FIFO contents)

	output reg [24:0] sdr_addr,               // byte address
	output reg [15:0] sdr_din,
	output reg        sdr_we,
	input             sdr_ack,

	output reg  [7:0] cfg0, cfg1, cfg2, cfg3, cfg4, cfg5, cfg6, cfg7, cfg8,
	output reg [31:0] img_len,
	output reg        loading,
	output reg        rom_loaded,
	output reg        hdr_bad,
	output reg [31:0] first_word,
	output reg        got_data,               // any word of the slot has arrived
	output reg        fifo_overflow
);

localparam [31:0] MAGIC     = 32'h47315031;   // "G1P1"
localparam [24:0] HDR_BYTES = 25'h0001000;

//----------------------------------------------------------------------------
// clk_74a: select the slot's writes, push {word index, data}
//----------------------------------------------------------------------------

wire        hit     = bridge_wr && (bridge_addr[31:28] == SLOT_HI);
wire [54:0] w_entry = {bridge_addr[24:2], bridge_wr_data};

(* ramstyle = "M10K" *) reg [54:0] mem [0:255];
reg   [8:0] rgray = 9'd0;               // read pointer, Gray (clk_sys; used here synchronised)
reg   [8:0] wptr  = 9'd0;               // binary, one bit wider than the address
reg   [8:0] wgray = 9'd0;
reg   [8:0] rgray_w1 = 9'd0, rgray_w2 = 9'd0;
wire  [8:0] wnext      = wptr + 9'd1;
wire  [8:0] wnext_gray = wnext ^ (wnext >> 1);

// full: the next write pointer's Gray code equals the read pointer's with the top two bits inverted
wire        full = (wnext_gray == {~rgray_w2[8:7], rgray_w2[6:0]});

always @(posedge clk_74a) begin
	rgray_w1 <= rgray;
	rgray_w2 <= rgray_w1;
	if (hit && !full) begin
		mem[wptr[7:0]] <= w_entry;
		wptr  <= wnext;
		wgray <= wnext_gray;
	end
end

reg ovf_74 = 1'b0;
always @(posedge clk_74a) if (hit && full) ovf_74 <= 1'b1;

// into clk_sys
reg [1:0] done_s = 2'b00;
reg [1:0] ovf_s  = 2'b00;
reg [8:0] wgray_s1 = 9'd0, wgray_s2 = 9'd0;
always @(posedge clk) begin
	done_s        <= {done_s[0], slots_complete};
	ovf_s         <= {ovf_s[0], ovf_74};
	wgray_s1      <= wgray;
	wgray_s2      <= wgray_s1;
	fifo_overflow <= ovf_s[1];
end

//----------------------------------------------------------------------------
// clk_sys: pop and store
//
// Two stages, so the FIFO read and the header decode overlap the SDRAM writes:
//   fetch  takes the next word out of the FIFO into nx_q (3 clocks) whenever
//          nx_q is free;
//   store  takes nx_q, decodes a header word or writes an image word to the
//          SDRAM as two 16-bit writes.
// A write takes about 9 clocks through the arbiter and the controller (the
// SDRAM slot is 10 clk_ram), so a bridge word is stored in about 19 clocks,
// 330 ns (12 MB/s): a quarter faster than the bridge's best (each bridge
// write is 8 bytes of address and data over its 2-bit SPI at 74.25 MHz:
// 431 ns at the least). Unpipelined it was 23.4 clocks, 408 ns, which a
// sustained 10.6 MB/s overran in simulation.
//----------------------------------------------------------------------------

reg   [8:0] rptr  = 9'd0;
wire        empty = (rgray == wgray_s2);

reg  [54:0] rd_q;
reg   [7:0] rd_a;

// fetch
localparam [1:0] F_IDLE = 2'd0, F_READ = 2'd1, F_TAKE = 2'd2;
reg   [1:0] fst  = F_IDLE;
reg         nx_v = 1'b0;
reg  [54:0] nx_q;
reg  [24:0] nx_byte;                          // its SDRAM byte address (an image word's)

// store
localparam [2:0] S_IDLE = 3'd0, S_HIW = 3'd1, S_LO = 3'd2, S_LOW = 3'd3;
reg   [2:0] st = S_IDLE;

reg  [31:0] cur_data;
reg         hdr_ok = 1'b0;
reg  [24:0] cur_byte;

initial begin
	loading    = 1'b0;
	rom_loaded = 1'b0;
	hdr_bad    = 1'b0;
	got_data   = 1'b0;
	sdr_we     = 1'b0;
end

wire take = (st == S_IDLE) && nx_v;           // the store stage takes nx_q this clock

always @(posedge clk) begin
	rd_q <= mem[rd_a];                       // registered read of the FIFO RAM (dual-clock block RAM)

	if (reset) begin
		fst        <= F_IDLE;
		nx_v       <= 1'b0;
		st         <= S_IDLE;
		rptr       <= 9'd0;
		rgray      <= 9'd0;
		rd_a       <= 8'd0;
		sdr_we     <= 1'b0;
		rom_loaded <= 1'b0;
		loading    <= 1'b0;
		hdr_ok     <= 1'b0;
		hdr_bad    <= 1'b0;
		got_data   <= 1'b0;
	end
	else begin
		// ---- fetch ----
		case (fst)
			F_IDLE: if (!empty && !nx_v) begin
				rd_a  <= rptr[7:0];
				rptr  <= rptr + 9'd1;
				rgray <= (rptr + 9'd1) ^ ((rptr + 9'd1) >> 1);
				fst   <= F_READ;
			end
			F_READ: fst <= F_TAKE;               // the RAM's data is in rd_q next clock
			F_TAKE: begin
				nx_q    <= rd_q;
				nx_byte <= {rd_q[54:32], 2'b00} - HDR_BYTES;
				nx_v    <= 1'b1;
				fst     <= F_IDLE;
			end
			default: fst <= F_IDLE;
		endcase
		if (take) nx_v <= 1'b0;                  // (F_TAKE never meets take: fetch waits for nx_v low)

		// ---- store ----
		case (st)
			S_IDLE: if (nx_v) begin
				got_data <= 1'b1;
				cur_data <= nx_q[31:0];
				if (nx_q[54:32] < 23'd1024) begin
					// header: words 0-4 mean something, the rest is padding
					case (nx_q[54:32])
						23'd0: begin
							first_word <= nx_q[31:0];
							hdr_ok     <= (nx_q[31:0] == MAGIC);
							hdr_bad    <= (nx_q[31:0] != MAGIC);
							loading    <= (nx_q[31:0] == MAGIC);
							rom_loaded <= 1'b0;
						end
						23'd1: img_len <= nx_q[31:0];
						23'd2: {cfg0, cfg1, cfg2, cfg3} <= nx_q[31:0];
						23'd3: {cfg4, cfg5, cfg6, cfg7} <= nx_q[31:0];
						23'd4: cfg8 <= nx_q[31:24];
						default: ;
					endcase
				end
				else if (hdr_ok) begin
					// an image word (none without a good header): the high half's write at once.
					// Bytes B0..B3 = [31:24], [23:16], [15:8], [7:0]; the word at 2n is {B(2n), B(2n+1)}
					cur_byte <= nx_byte;
					sdr_addr <= nx_byte;
					sdr_din  <= nx_q[31:16];
					sdr_we   <= 1'b1;
					st       <= S_HIW;
				end
			end
			S_HIW: if (sdr_ack) begin
				sdr_we <= 1'b0;                  // low for a clock: the snoopers count rising edges
				st     <= S_LO;
			end
			S_LO: begin
				sdr_addr <= cur_byte + 25'd2;
				sdr_din  <= cur_data[15:0];
				sdr_we   <= 1'b1;
				st       <= S_LOW;
			end
			S_LOW: if (sdr_ack) begin
				sdr_we <= 1'b0;
				st     <= S_IDLE;
			end
			default: st <= S_IDLE;
		endcase

		// all of it stored: the host is done, the header was good, nothing left in the FIFO,
		// the fetch stage or the store stage
		if (done_s[1] && hdr_ok && empty && fst == F_IDLE && !nx_v && st == S_IDLE && !sdr_we) begin
			rom_loaded <= 1'b1;
			loading    <= 1'b0;
		end
	end
end

endmodule
