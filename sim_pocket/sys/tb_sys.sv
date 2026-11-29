//============================================================================
//  tb_sys.sv - system simulation top (Verilator; sim_main.cpp drives it)
//
//  The G1 system (rtl/pocket/g1_pocket.sv) with the ROM loader and the save
//  slot / Core Settings block as core_top.v connects them, the SDRAM and SRAM
//  chip models in place of the Pocket's chips. The harness plays the Pocket's
//  host: it writes the ROM file and the save slot through the bridge, says
//  the slots are complete, releases the core, reads the save back.
//
//  At the end (check = 1) the results are printed and compared with
//  expect.hex (tools: make_test_rom.py): the 68000 test program's result word
//  and loop count in the SRAM, the RLE checksums it copied there (Pit
//  Fighter), the SDRAM self-test's result.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module tb_sys
#(
	parameter GAME = 1,
	parameter STATUS_BOXES = 0
)
(
	input             clk_74a,
	input             clk_sys,
	input             clk_ram,
	input             pll_locked,

	input             bridge_wr,
	input             bridge_rd,
	input      [31:0] bridge_addr,
	input      [31:0] bridge_wr_data,
	output     [31:0] bridge_rd_data,
	input             slots_complete,
	input             run_req,
	input             in_menu,

	input      [31:0] cont1_key,

	output            ce_pix,
	output     [23:0] vid_rgb,
	output            vid_de,
	output            vid_hs,
	output            vid_vs,
	output signed [15:0] audio,
	output            sdram_ready,
	output            board_run,
	output            loaded,
	output            fifo_ovf,

	input             check,
	output reg        check_pass = 1'b0,
	output reg        check_done = 1'b0,
	output     [15:0] result_word,
	output     [15:0] loop_count
);

// ---- the ROM loader ----
wire [24:0] ldr_addr;
wire [15:0] ldr_din;
wire        ldr_we, ldr_ack;
wire  [7:0] cfg0, cfg1, cfg2, cfg3, cfg4, cfg5, cfg6, cfg7, cfg8;
wire [31:0] img_len, first_word;
wire        rom_loading, rom_loaded, hdr_bad, got_data, fifo_overflow;

reg  [2:0] lock_s = 3'd0;
always @(posedge clk_sys) lock_s <= {lock_s[1:0], pll_locked};
wire locked_sys = lock_s[2];

g1_pocket_dl #(.SLOT_HI(4'h1)) rom_dl (
	.clk_74a(clk_74a), .bridge_wr(bridge_wr), .bridge_addr(bridge_addr), .bridge_wr_data(bridge_wr_data),
	.slots_complete(slots_complete),
	.clk(clk_sys), .reset(~locked_sys),
	.sdr_addr(ldr_addr), .sdr_din(ldr_din), .sdr_we(ldr_we), .sdr_ack(ldr_ack),
	.cfg0(cfg0), .cfg1(cfg1), .cfg2(cfg2), .cfg3(cfg3), .cfg4(cfg4), .cfg5(cfg5), .cfg6(cfg6), .cfg7(cfg7), .cfg8(cfg8),
	.img_len(img_len), .loading(rom_loading), .rom_loaded(rom_loaded), .hdr_bad(hdr_bad),
	.first_word(first_word), .got_data(got_data), .fifo_overflow(fifo_overflow)
);

// ---- the save slot and Core Settings ----
wire  [8:0] nv_addr;
wire        nv_we;
wire [31:0] nv_din, nv_dout, nv_rd_data;
wire        opt_service, opt_pal_mame, opt_pause_menu, opt_status, opt_reset_tgl;
wire  [1:0] opt_sens;

pocket_nvram nvram (
	.clk(clk_74a), .bridge_addr(bridge_addr), .bridge_rd(bridge_rd), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data),
	.rd_data(nv_rd_data),
	.nv_addr(nv_addr), .nv_we(nv_we), .nv_din(nv_din), .nv_dout(nv_dout),
	.dt_addr(), .dt_wren(), .dt_data(), .dt_q(32'd0),
	.svc_test(opt_service), .pal_mame(opt_pal_mame), .pause_menu(opt_pause_menu), .sens(opt_sens),
	.status_box(opt_status), .reset_tgl(opt_reset_tgl)
);
assign bridge_rd_data = nv_rd_data;

reg nv_seen = 1'b0;
always @(posedge clk_74a) if (nv_we) nv_seen <= 1'b1;

// ---- the G1 ----
wire [15:0] dq_i, dq_o;
wire        dq_oe;
wire [12:0] dram_a;
wire  [1:0] dram_ba;
wire        dram_dqml, dram_dqmh, dram_ras_n, dram_cas_n, dram_we_n, dram_cke;
wire [16:0] sram_a;
wire [15:0] sram_q, sram_d;
wire        sram_dq_oe, sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n;

g1_pocket #(.GAME(GAME), .STATUS_BOXES(STATUS_BOXES)) g1 (
	.clk_sys(clk_sys), .clk_ram(clk_ram), .pll_locked(locked_sys),
	.run_req(run_req), .slots_complete(slots_complete), .in_menu(in_menu),
	.ldr_addr(ldr_addr), .ldr_din(ldr_din), .ldr_we(ldr_we), .ldr_ack(ldr_ack),
	.ldr_cfg({cfg0, cfg1, cfg2, cfg3, cfg4, cfg5, cfg6, cfg7, cfg8}),
	.loading(rom_loading), .rom_loaded(rom_loaded), .hdr_bad(hdr_bad), .got_data(got_data),
	.first_word(first_word), .fifo_overflow(fifo_overflow),
	.opt_service(opt_service), .opt_pal_mame(opt_pal_mame), .opt_pause_menu(opt_pause_menu),
	.opt_sens(opt_sens), .opt_status(opt_status), .opt_reset_tgl(opt_reset_tgl),
	.nv_clk(clk_74a), .nv_addr(nv_addr), .nv_we(nv_we), .nv_din(nv_din), .nv_dout(nv_dout), .nv_seen(nv_seen),
	.cont1_key(cont1_key), .cont2_key(32'd0), .cont3_key(32'd0), .cont1_joy(32'h80808080), .cont1_trig(16'd0),
	.SDRAM_DQ_I(dq_i), .SDRAM_DQ_O(dq_o), .SDRAM_DQ_OE(dq_oe),
	.SDRAM_A(dram_a), .SDRAM_BA(dram_ba), .SDRAM_DQML(dram_dqml), .SDRAM_DQMH(dram_dqmh),
	.SDRAM_nRAS(dram_ras_n), .SDRAM_nCAS(dram_cas_n), .SDRAM_nWE(dram_we_n), .SDRAM_CKE(dram_cke),
	.sdram_ready(sdram_ready),
	.sram_a(sram_a), .sram_dq_i(sram_q), .sram_dq_o(sram_d), .sram_dq_oe(sram_dq_oe),
	.sram_oe_n(sram_oe_n), .sram_we_n(sram_we_n), .sram_ub_n(sram_ub_n), .sram_lb_n(sram_lb_n),
	.ce_pix(ce_pix), .vid_rgb(vid_rgb), .vid_de(vid_de), .vid_hs(vid_hs), .vid_vs(vid_vs),
	.audio(audio)
);

wire [31:0] sd_viol, sr_viol;

sdram_chip u_sdram_chip (
	.clk(clk_ram), .a(dram_a), .ba(dram_ba), .nras(dram_ras_n), .ncas(dram_cas_n), .nwe(dram_we_n),
	.cke(dram_cke), .dqml(dram_dqml), .dqmh(dram_dqmh), .dq_o(dq_o), .dq_oe(dq_oe), .dq_i(dq_i),
	.n_viol(sd_viol)
);

sram_chip u_sram_chip (
	.clk(clk_sys), .a(sram_a), .oe_n(sram_oe_n), .we_n(sram_we_n), .ub_n(sram_ub_n), .lb_n(sram_lb_n),
	.dq_o(sram_d), .dq_oe(sram_dq_oe), .dq_i(sram_q), .n_viol(sr_viol)
);

assign board_run = g1.rst_n;

wire [8:0] fifo_level = rom_dl.wptr - rom_dl.rptr;

// the loader's pace: clk_sys clocks per SDRAM write while the FIFO holds a backlog
// (two words or more), so the loader, not the host, sets the pace
reg [31:0] ld_busy_clk = 0, ld_writes = 0;
reg        ld_report = 1'b0;
always @(posedge clk_sys) begin
	if (fifo_level >= 9'd2 && fifo_level < 9'd300) begin
		ld_busy_clk <= ld_busy_clk + 1;
		if (ldr_ack) ld_writes <= ld_writes + 1;
	end
	if (rom_loaded && !ld_report) begin
		ld_report <= 1'b1;
		if (ld_writes < 1000)
			$display("loader: no backlog in the FIFO (it kept up with the host)");
		else
			$display("loader: %0d SDRAM writes with words waiting, %0d.%02d clk_sys each (%0d ns a 4-byte bridge word)",
			         ld_writes, ld_busy_clk / ld_writes, (ld_busy_clk * 100 / ld_writes) % 100,
			         ld_busy_clk * 2 * 17460 / ld_writes / 1000);
	end
end

// the loader FIFO's level (sampled in clk_sys; the write pointer crosses clocks, so it is approximate)
reg  [8:0] fifo_max = 9'd0;
reg [31:0] fifo_n = 0;
always @(posedge clk_sys) begin
	if (fifo_level > fifo_max && fifo_level < 9'd300) fifo_max <= fifo_level;
	fifo_n <= fifo_n + 1;
	if (fifo_n[20:0] == 0) begin          // every 37 ms, when it is worth a look
		if (fifo_max >= 9'd64)
			$display("fifo: level %0d, highest in the last 37 ms %0d (of 256)", fifo_level, fifo_max);
		fifo_max <= 9'd0;
	end
end
assign loaded    = rom_loaded;
assign fifo_ovf  = fifo_overflow;

// SRAM word n is work RAM $FF8000 + 2n
assign result_word = u_sram_chip.mem[17'h3FF0];      // $FFFFE0
assign loop_count  = u_sram_chip.mem[17'h3FF1];      // $FFFFE2

// ---- the checks ----
reg [15:0] expect_mem [0:31];
initial $readmemh("expect.hex", expect_mem);

integer i, bad;
always @(posedge clk_sys)
	if (check && !check_done) begin
		check_done <= 1'b1;
		bad = 0;
		$display("check: result word $%04x (want $600D), main loop count %0d", result_word, loop_count);
		if (result_word != 16'h600D) bad = bad + 1;
		if (loop_count == 16'd0) bad = bad + 1;
		$display("check: SDRAM self-test %s, capture setting S%0d%s", g1.st_ran ? (g1.st_result ? "PASSED" : "FAILED") : "NOT RUN",
		         g1.cap_sel, g1.st_best_valid ? " (measured)" : "");
		if (!g1.st_ran || !g1.st_result) bad = bad + 1;
		if (GAME == 1) begin
			for (i = 0; i < 16; i = i + 1)
				if (u_sram_chip.mem[17'h1000 + i] != expect_mem[i]) begin
					if (bad < 8) $display("check: RLE checksum %0d: $%04x, want $%04x", i, u_sram_chip.mem[17'h1000 + i], expect_mem[i]);
					bad = bad + 1;
				end
			$display("check: RLE checksums 0-15 (Pit Fighter's CHECKSUM write-back) compared");
		end
		$display("check: SDRAM model violations %0d, SRAM model violations %0d, loader FIFO overflow %0d", sd_viol, sr_viol, fifo_overflow);
		if (sd_viol != 0 || sr_viol != 0 || fifo_overflow) bad = bad + 1;
		check_pass <= (bad == 0);
		$display("check: %s", bad == 0 ? "PASS" : "FAIL");
	end

endmodule
