//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_pocket.sv -- the G1 system: the MiSTer core's Arcade-Atari-G1.sv
//  without the MiSTer framework
//
//  The board (g1_top), video (g1_video), motion objects (g1_rle), JSA II
//  sound board (g1_jsa2), the SDRAM arbiter, controller and boot self-test,
//  as the MiSTer core wires them (build 165), with the Pocket's parts in
//  place of the framework's:
//
//    ROM download    the loader port is driven by rtl/pocket/g1_pocket_dl.sv
//                    (data slot 0) in place of g1_rom_loader (ioctl)
//    configuration   the 9 MRA bytes come in the ROM file's header
//    work RAM        $FF8000-$FFFFFF in the Pocket's SRAM (g1_sram.sv)
//    EEPROM save     data slot 1, through the bridge (g1_eeprom.sv)
//    OSD             Core Settings (pocket_nvram.sv): Service Mode, Color
//                    Palette, Pause when menu open, Reset, Analog
//                    Sensitivity, Status Boxes
//    controllers     the Pocket's (cont1-3_key, cont1_joy/trig)
//    video / audio   to core_top.v (the scaler and the I2S output)
//
//  One game per bitstream. GAME (0 Hydra, 1 Pit Fighter) is set by the
//  Quartus revision (G1_GAME_HYDRA / G1_GAME_PITFIGHT macros in core_top.v).
//  The configuration's game id and ADC flag are fixed at GAME whatever the
//  ROM header says, so synthesis drops the other game's paths (Hydra's yoke,
//  pedal and ADC0809 in the Pit Fighter bitstream; Pit Fighter's RLE checksum
//  and three-player inputs in the Hydra one). A ROM file for the other game
//  is refused: the board stays in reset (Status Boxes, row 2, box 14).
//  Everything else in the header (Slapstic type and window, the clip window,
//  playfield offset, flags) is the set's own, as in its MRA.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//  Clock domains: clk_sys (57.27 MHz), clk_ram (114.55 MHz, 2 x clk_sys,
//  same PLL, phase aligned), nv_clk (the bridge's clk_74a, EEPROM port only)
//============================================================================

`default_nettype none

module g1_pocket
    import g1_pkg::*;
#(
    parameter int GAME = 1,                // 0 Hydra, 1 Pit Fighter
    parameter int STATUS_BOXES = 0         // 1: the Status Boxes (debug builds); 0: none, and synthesis
                                           // drops the panel and its diagnostics (production)
)(
    input  wire         clk_sys,
    input  wire         clk_ram,
    input  wire         pll_locked,        // synchronised to clk_sys

    input  wire         run_req,           // the host has released the core (any clock; synchronised here)
    input  wire         slots_complete,    // the host has loaded every data slot (any clock)
    input  wire         in_menu,           // the Pocket's menu is open (any clock)

    // ---- ROM loader (g1_pocket_dl) ----------------------------------------
    input  wire [24:0]  ldr_addr,
    input  wire [15:0]  ldr_din,
    input  wire         ldr_we,
    output wire         ldr_ack,
    input  wire [71:0]  ldr_cfg,           // the 9 configuration bytes, byte 0 in 71:64
    input  wire         loading,           // a good header has arrived, the image is coming
    input  wire         rom_loaded,
    input  wire         hdr_bad,
    input  wire         got_data,
    input  wire [31:0]  first_word,
    input  wire         fifo_overflow,

    // ---- Core Settings (any clock; synchronised here) ----------------------
    input  wire         opt_service,
    input  wire         opt_pal_mame,
    input  wire         opt_pause_menu,
    input  wire  [1:0]  opt_sens,
    input  wire         opt_status,
    input  wire         opt_reset_tgl,

    // ---- EEPROM save port (pocket_nvram), on nv_clk -----------------------
    input  wire         nv_clk,
    input  wire  [8:0]  nv_addr,
    input  wire         nv_we,
    input  wire [31:0]  nv_din,
    output wire [31:0]  nv_dout,
    input  wire         nv_seen,           // the host has written the save slot (any clock)

    // ---- Controllers (clk_74a domain, quasi-static; registered here) -------
    input  wire [31:0]  cont1_key,
    input  wire [31:0]  cont2_key,
    input  wire [31:0]  cont3_key,
    input  wire [31:0]  cont1_joy,
    input  wire [15:0]  cont1_trig,

    // ---- SDRAM pins --------------------------------------------------------
`ifdef SDRAM_SIM
    input  wire [15:0]  SDRAM_DQ_I,
    output wire [15:0]  SDRAM_DQ_O,
    output wire         SDRAM_DQ_OE,
`else
    inout  wire [15:0]  SDRAM_DQ,
`endif
    output wire [12:0]  SDRAM_A,
    output wire  [1:0]  SDRAM_BA,
    output wire         SDRAM_DQML,
    output wire         SDRAM_DQMH,
    output wire         SDRAM_nRAS,
    output wire         SDRAM_nCAS,
    output wire         SDRAM_nWE,
    output wire         SDRAM_CKE,
    output wire         sdram_ready,       // the SDRAM's power-up sequence is done (clk_ram)

    // ---- SRAM pins -----------------------------------------------------------
    output wire [16:0]  sram_a,
`ifdef SRAM_SIM
    input  wire [15:0]  sram_dq_i,
    output wire [15:0]  sram_dq_o,
    output wire         sram_dq_oe,
`else
    inout  wire [15:0]  sram_dq,
`endif
    output wire         sram_oe_n,
    output wire         sram_we_n,
    output wire         sram_ub_n,
    output wire         sram_lb_n,

    // ---- Video: 336 x 240, a pixel per ce_pix (7.159 MHz) ------------------
    output wire         ce_pix,
    output logic [23:0] vid_rgb,
    output logic        vid_de,
    output logic        vid_hs,            // the board's sync levels (core_top makes the pulses)
    output logic        vid_vs,

    // ---- Audio: signed 16-bit mono, at clk_sys ------------------------------
    output wire signed [15:0] audio
);

    localparam bit IS_PITFIGHT = (GAME == 1);
    localparam bit IS_HYDRA    = (GAME == 0);

    //========================================================================
    //  Settings and host signals into clk_sys
    //========================================================================
    logic [2:0] run_s, done_s, menu_s, svc_s, pal_s, pmenu_s, stat_s, rtg_s, nvs_s;
    logic [1:0] sens_q;
    always_ff @(posedge clk_sys) begin
        run_s   <= {run_s[1:0],   run_req};
        done_s  <= {done_s[1:0],  slots_complete};
        menu_s  <= {menu_s[1:0],  in_menu};
        svc_s   <= {svc_s[1:0],   opt_service};
        pal_s   <= {pal_s[1:0],   opt_pal_mame};
        pmenu_s <= {pmenu_s[1:0], opt_pause_menu};
        stat_s  <= {stat_s[1:0],  opt_status};
        rtg_s   <= {rtg_s[1:0],   opt_reset_tgl};
        nvs_s   <= {nvs_s[1:0],   nv_seen};
        sens_q  <= opt_sens;      // quasi-static: a menu choice
    end

    // The controllers come from the bridge's clock; each bit is a slow level,
    // taken through two registers. A slot's buttons count only if it holds a
    // pad: type (bits 31:28) 1 the Pocket's own, 2 a docked pad, 3 a docked
    // pad with analog sticks (4 and 5, a keyboard or mouse, carry other data).
    logic [31:0] k1_s, k2_s, k3_s, joy1_s, k1, k2, k3, joy1;
    logic [15:0] trig1_s, trig1;
    always_ff @(posedge clk_sys) begin
        k1_s <= cont1_key; k2_s <= cont2_key; k3_s <= cont3_key;
        joy1_s <= cont1_joy; trig1_s <= cont1_trig;
        k1 <= is_pad(k1_s); k2 <= is_pad(k2_s); k3 <= is_pad(k3_s);
        joy1 <= joy1_s; trig1 <= trig1_s;
    end

    function automatic [31:0] is_pad(input [31:0] k);
        is_pad = (k[31:28] >= 4'd1 && k[31:28] <= 4'd3) ? k : 32'd0;
    endfunction

    //========================================================================
    //  Reset
    //========================================================================
    // A Reset from Core Settings, or a Service Mode change, holds the game in
    // reset for 1.1 ms (65,535 clocks): the games read the test switch at boot.
    logic [15:0] menu_rst = 16'd0;
    always_ff @(posedge clk_sys)
        if (rtg_s[2] ^ rtg_s[1]) menu_rst <= 16'hFFFF;
        else if (menu_rst != 16'd0) menu_rst <= menu_rst - 16'd1;

    // The game's id from the ROM header: this bitstream runs only its own game.
    wire  [7:0] hdr_game   = ldr_cfg[71:64];
    wire        wrong_game = rom_loaded && (hdr_game != 8'(GAME));

    wire        sram_ready;
    logic       st_pending = 1'b0;
    wire        st_busy;

    //   rst_n      game logic (CPUs, video, RLE engine, sound). Held until the
    //              ROM is in, the host has released the core and the SDRAM
    //              self-test is done (it borrows the CPU memory channel).
    //   rst_n_mem  loader, arbiter and SDRAM path: run once the PLL locks.
    wire reset_c = ~pll_locked | ~rom_loaded | ~run_s[2] | wrong_game | ~sram_ready
                 | st_pending | st_busy | (menu_rst != 16'd0);

    // Reset is released only where the board's raster, which starts from
    // (0, 0), carries on from the idle raster sent while it was held (see the
    // picture section): seamless, and the two stay in step from then on, so
    // going back into reset is seamless too. It waits up to a frame.
    wire  release_ok;
    logic rst_n = 1'b0;
    always_ff @(posedge clk_sys)
        if (reset_c)         rst_n <= 1'b0;
        else if (release_ok) rst_n <= 1'b1;

    wire rst_n_mem  = pll_locked;
    wire load_clear = ~pll_locked;

    //========================================================================
    //  Clock enables
    //========================================================================
    wire pause_freeze, pause_request;
    wire ce_cpu_p1, ce_cpu_p2, ce_14m, ce_ym, ce_6502, ce_oki;
    wire ce_pix_b;

    g1_ce u_ce
    (
        .clk       (clk_sys),
        .rst_n     (rst_n),
        .cpu_div2  (1'b0),
        .freeze    (pause_freeze),
        .ce_pix    (ce_pix_b),
        .ce_cpu_p1 (ce_cpu_p1),
        .ce_cpu_p2 (ce_cpu_p2),
        .ce_14m    (ce_14m),
        .ce_ym     (ce_ym),
        .ce_6502   (ce_6502),
        .ce_oki    (ce_oki)
    );

    //========================================================================
    //  Configuration (the MRA's index 1, from the ROM header)
    //========================================================================
    g1_cfg_t cfg;
    always_comb begin
        cfg.game_id       = 8'(GAME);                  // fixed: this bitstream's game
        cfg.slap_type     = ldr_cfg[63:56];
        cfg.slap_base     = ldr_cfg[55:48];
        cfg.mo_left       = ldr_cfg[47:40];
        cfg.mo_right      = ldr_cfg[39:32];
        cfg.pf_xoffset    = ldr_cfg[31:24];
        cfg.flags         = {ldr_cfg[23:17], IS_HYDRA}; // bit 0, the ADC0809: Hydra's
        cfg.rle_objects_h = ldr_cfg[15:8];
        cfg.rle_objects_l = ldr_cfg[7:0];
    end

    wire        is_pitfight = IS_PITFIGHT;
    wire        has_adc     = IS_HYDRA;
    wire [10:0] obj_count   = IS_PITFIGHT ? RLE_OBJCOUNT_PITFIGHT[10:0]
                                          : RLE_OBJCOUNT_HYDRA[10:0];

    // One-shot when the ROM is in: starts the SDRAM self-test and the RLE
    // prescan. The latches hold a request until its consumer is busy.
    logic rom_loaded_d = 1'b0;
    always_ff @(posedge clk_sys) rom_loaded_d <= rom_loaded;
    wire load_complete = rom_loaded && !rom_loaded_d;

    logic pf_pending = 1'b0;
    wire  prescan_busy;
    always_ff @(posedge clk_sys) begin
        if (load_complete) st_pending <= 1'b1;
        else if (st_busy)  st_pending <= 1'b0;

        if (load_complete)     pf_pending <= 1'b1;
        else if (prescan_busy) pf_pending <= 1'b0;
    end

    //========================================================================
    //  SDRAM
    //========================================================================
    wire [24:0] cpu_rom_addr, tile_rom_addr, rle_rom_addr, oki_rom_addr;
    wire        cpu_rom_req,  tile_rom_req,  rle_rom_req,  oki_rom_req;
    wire [15:0] cpu_rom_dout, tile_rom_dout, rle_rom_dout, oki_rom_dout;
    wire        cpu_rom_ack,  tile_rom_ack,  rle_rom_ack,  oki_rom_ack;
    wire        tile_rom_gnt;

    wire [24:0] jsa_prog_addr;
    wire        jsa_prog_req;
    wire        jsa_prog_ack;

    wire [24:0] sdr_addr;
    wire [15:0] sdr_din;
    wire        sdr_we, sdr_rd;
    wire [15:0] sdr_dout;
    wire        sdr_ready;

    // ---- CPU channel: 68000 and 6502 (as the MiSTer top) ------------------
    wire [24:0] st_addr;
    wire        st_req, st_done, st_pass, st_solo;
    wire [2:0]  st_sw_sel, st_best_sel;
    wire        st_sw_on, st_best_valid;

    logic        cpu_owner_68k;
    logic        cpu_arb_req;
    logic [24:0] cpujsa_addr_held;

    always_ff @(posedge clk_sys) begin
        if (!rst_n_mem) begin
            cpu_arb_req      <= 1'b0;
            cpu_owner_68k    <= 1'b0;
            cpujsa_addr_held <= '0;
        end
        else if (!cpu_arb_req) begin
            if (!st_busy) begin
                if (cpu_rom_req) begin
                    cpu_owner_68k    <= 1'b1;
                    cpujsa_addr_held <= cpu_rom_addr;
                    cpu_arb_req      <= 1'b1;
                end
                else if (jsa_prog_req) begin
                    cpu_owner_68k    <= 1'b0;
                    cpujsa_addr_held <= jsa_prog_addr;
                    cpu_arb_req      <= 1'b1;
                end
            end
        end
        else if (cpu_rom_ack) begin
            cpu_arb_req <= 1'b0;
        end
    end

    wire cpu_rom_ack_68k = cpu_rom_ack &&  cpu_owner_68k && !st_busy;
    assign jsa_prog_ack  = cpu_rom_ack && !cpu_owner_68k && !st_busy
                        && (cpujsa_addr_held == jsa_prog_addr);

    g1_sdram_arb u_arb
    (
        .clk       (clk_sys),
        .rst_n     (rst_n_mem),
        .ld_addr   (ldr_addr),   .ld_din   (ldr_din),   .ld_we   (ldr_we),
        .ld_ack    (ldr_ack),
        .cpu_addr  (st_busy ? st_addr : cpujsa_addr_held),
        .cpu_req   (st_busy ? st_req  : cpu_arb_req),
        .cpu_dout  (cpu_rom_dout),  .cpu_ack  (cpu_rom_ack),
        .tile_addr (tile_rom_addr), .tile_req (tile_rom_req), .tile_gnt (tile_rom_gnt),
        .tile_dout (tile_rom_dout), .tile_ack (tile_rom_ack),
        .rle_addr  (rle_rom_addr),  .rle_req  (rle_rom_req),
        .rle_dout  (rle_rom_dout),  .rle_ack  (rle_rom_ack),
        .oki_addr  (oki_rom_addr),  .oki_req  (oki_rom_req),
        .oki_dout  (oki_rom_dout),  .oki_ack  (oki_rom_ack),
        .sdr_addr  (sdr_addr),
        .dbg_cpu_done_addr (),
        .solo_cpu  (st_busy & st_solo),
        .sdr_din   (sdr_din),
        .sdr_we    (sdr_we),
        .sdr_rd    (sdr_rd),
        .sdr_dout  (sdr_dout),
        .sdr_ready (sdr_ready)
    );

    // SDRAM capture setting {rd_half, rd_phase}: the self-test's sweep while
    // it measures, then the best it measured; S4 (t8 Fall) until then.
    localparam [2:0] CAP_DEFAULT = 3'd4;
    logic [2:0] cap_sel;
    always_comb begin
        if (st_sw_on)           cap_sel = st_sw_sel;
        else if (st_best_valid) cap_sel = st_best_sel;
        else                    cap_sel = CAP_DEFAULT;
    end

    wire sdram_nCS_unused, which_controller;

    g1_sdram_iface u_sdram
    (
        .rd_phase   (cap_sel[1:0]),
        .rd_half    (cap_sel[2]),
        .dbg_refresh_count (),
        .dbg_dq7    (), .dbg_dq8  (),
        .dbg_dq9    (), .dbg_dq10 (),
`ifdef SDRAM_SIM
        .SDRAM_DQ_I (SDRAM_DQ_I),
        .SDRAM_DQ_O (SDRAM_DQ_O),
        .SDRAM_DQ_OE(SDRAM_DQ_OE),
`else
        .SDRAM_DQ   (SDRAM_DQ),
`endif
        .SDRAM_A    (SDRAM_A),
        .SDRAM_BA   (SDRAM_BA),
        .SDRAM_DQML (SDRAM_DQML),
        .SDRAM_DQMH (SDRAM_DQMH),
        .SDRAM_nCS  (sdram_nCS_unused),   // the Pocket's SDRAM has no CS pin
        .SDRAM_nRAS (SDRAM_nRAS),
        .SDRAM_nCAS (SDRAM_nCAS),
        .SDRAM_nWE  (SDRAM_nWE),
        .SDRAM_CKE  (SDRAM_CKE),

        .init       (~pll_locked),
        .clk        (clk_ram),

        .addr       (sdr_addr),
        .din        (sdr_din),
        .dout       (sdr_dout),
        .rd         (sdr_rd),
        .we         (sdr_we),
        .ready      (sdr_ready),
        .init_done  (sdram_ready),
        .which_controller (which_controller)
    );

    //========================================================================
    //  SDRAM self-test (as the MiSTer core: measures the eight read-capture
    //  settings at boot and uses the best, so the Pocket's own board delays
    //  are measured, not guessed)
    //========================================================================
    // The simulation (sim_pocket/sys) may test a shorter range: the whole
    // image read twice is 7.5 million SDRAM reads.
`ifdef G1_SIM_SELFTEST_END
    localparam [24:0] ST_END = `G1_SIM_SELFTEST_END;
`else
    localparam [24:0] ST_END = 25'h390600;
`endif

    g1_sdram_selftest #(.TEST_END(ST_END)) u_selftest
    (
        .clk           (clk_sys),
        .rst_n         (~load_clear),
        .load_active   (loading),
        .load_addr     (ldr_addr),
        .load_data     (ldr_din),
        .load_we       (ldr_we),
        .load_complete (st_pending),
        .rd_addr       (st_addr),
        .rd_req        (st_req),
        .rd_dout       (cpu_rom_dout),
        .rd_ack        (cpu_rom_ack),
        .busy          (st_busy),
        .done          (st_done),
        .pass          (st_pass),
        .sum_written   (),
        .sum_read      (),
        .sum_read_1    (),
        .solo_pass     (st_solo),
        .rep_err       (),
        .rep_ref       (),
        .sweep_sel     (st_sw_sel),
        .sweep_on      (st_sw_on),
        .sweep_err     (),
        .best_sel      (st_best_sel),
        .best_valid    (st_best_valid),
        .best_clean    (),
        .mix_written   (),
        .mix_read      (),
        .first_bad_addr(),
        .had_bad_addr  ()
    );

    logic st_ran = 1'b0, st_result = 1'b0;
    always_ff @(posedge clk_sys)
        if (st_done) begin
            st_ran    <= 1'b1;
            st_result <= st_pass;
        end

    //========================================================================
    //  Inputs
    //========================================================================
    // The MiSTer core's input code is kept: each pad is turned into a MiSTer
    // joystick word ([0] right [1] left [2] down [3] up, then the MRA's
    // buttons from bit 4) and the rest is as in Arcade-Atari-G1.sv.
    //
    // Pocket keys: [0] up [1] down [2] left [3] right [4] A [5] B [6] X [7] Y
    // [8] L1 [9] R1 [10] L2 [11] R2 [12] L3 [13] R3 [14] Select [15] Start.
    //
    //   Pit Fighter  [4] Punch A  [5] Kick B  [6] Jump X  [7] Start Start
    //                [8] Coin Select  [9] Pause L1 or L2
    //   Hydra        [4] Left Trigger A  [5] Right Trigger B  [6] Left Thumb X
    //                [7] Right Thumb Y  [8] Boost L1  [9] Pedal R1 or Start
    //                [10] Coin Select  [11] Pause L2 (a dock pad's; the
    //                Pocket itself has none: Pause when menu open)
    function automatic [31:0] pad(input [31:0] k);
        pad = 32'd0;
        pad[0] = k[3];  pad[1] = k[2];  pad[2] = k[1];  pad[3] = k[0];
        if (IS_PITFIGHT) begin
            pad[4] = k[4];  pad[5] = k[5];  pad[6] = k[6];  pad[7] = k[15];
            pad[8] = k[14]; pad[9] = k[8] | k[10];
        end else begin
            pad[4] = k[4];  pad[5] = k[5];  pad[6] = k[6];  pad[7] = k[7];
            pad[8] = k[8];  pad[9] = k[9] | k[15];
            pad[10] = k[14]; pad[11] = k[10];
        end
    endfunction

    wire [31:0] joystick_0 = pad(k1);
    wire [31:0] joystick_1 = pad(k2);
    wire [31:0] joystick_2 = pad(k3);

    // Service/test switch (IN0 bit 14, active low), from Core Settings.
    wire        service = ~svc_s[2];
    wire        vblank_status;
    wire [7:0]  adc_data;
    wire        adc_eoc;
    wire [7:0]  snd_cmd, snd_resp;
    wire        snd_cmd_wr, snd_reset, snd_int, snd_ready;

    function automatic [15:0] pf_in0(input [31:0] j);
        pf_in0 = 16'hFFFF;
        pf_in0[0] = ~j[2];            // down
        pf_in0[1] = ~j[3];            // up
        pf_in0[2] = ~j[0];            // right
        pf_in0[3] = ~j[1];            // left
        pf_in0[4] = ~j[4];            // punch
        pf_in0[5] = ~j[5];            // kick
        pf_in0[6] = ~(j[6] | j[7]);   // jump / start
    endfunction

    wire [15:0] hydra_in0 = {
        vblank_status,          // 15  VBLANK, active high
        service,                // 14  service, active low
        adc_eoc,                // 13  ADC end of conversion, active high
        ~snd_ready,             // 12  main-to-sound latch full, active low
        7'h7F,                  // 11:5 unused
        ~joystick_0[8],         //  4  Boost
        ~joystick_0[7],         //  3  Right Thumb
        ~joystick_0[6],         //  2  Left Thumb
        ~joystick_0[5],         //  1  Right Trigger
        ~joystick_0[4]          //  0  Left Trigger
    };

    // Coins: player 1's into the left mech, players 2 and 3 into the right
    // (the JSA II's third coin input is credited by neither game).
    wire coin_p1 = IS_PITFIGHT ? joystick_0[8] : joystick_0[10];
    wire coin_p2 = IS_PITFIGHT ? joystick_1[8] : joystick_1[10];
    wire coin_p3 = IS_PITFIGHT ? joystick_2[8] : joystick_2[10];
    wire coin_left  = coin_p1;
    wire coin_right = coin_p2 | coin_p3;

    wire [15:0] p3 = pf_in0(joystick_2);
    wire [15:0] p2 = pf_in0(joystick_1);
    wire [15:0] in1 = {1'b1, p2[6:0], 1'b1, p3[6:0]};

    wire [15:0] pf_in0_bits = pf_in0(joystick_0);
    wire [15:0] pitfight_in0 = {
        vblank_status,          // 15
        service,                // 14
        1'b1,                   // 13  ADC EOC -- no ADC on Pit Fighter, pulled up
        ~snd_ready,             // 12
        1'b1,                   // 11  JAM-c, spare
        p2[6:4],                // 10:8 Jump 2, Kick 2, Punch 2 (active low)
        1'b1,                   //  7  JAM-25, spare
        pf_in0_bits[6:0]
    };

    wire [15:0] in0 = IS_PITFIGHT ? pitfight_in0 : hydra_in0;

    wire [1:0] adc_chan_sel;
    wire       adc_start;

    function automatic near_centre(input [7:0] v);
        near_centre = (v >= 8'd96) && (v <= 8'd160);
    endfunction

    logic vbl_d;
    always_ff @(posedge clk_sys) vbl_d <= vblank_status;
    wire  frame_tick = vblank_status & ~vbl_d;

    generate if (IS_HYDRA) begin : hydra_ctl
        // The yoke from a dock controller's left stick (or the d-pad), the
        // pedal from R1 / Start (ramped), the right stick pushed up or the
        // right analog trigger. The Pocket reports sticks unsigned, centre
        // 128; a stick counts only once it has been seen near the centre, so
        // a pad without sticks (or the Pocket itself) cannot hold the yoke
        // at full lock.
        wire [7:0] lx = joy1[7:0],   ly = joy1[15:8];
        wire [7:0] rx = joy1[23:16], ry = joy1[31:24];
        wire       dock_pad = (k1[31:28] == 4'd3);      // a docked pad with analog sticks
        logic l_ok = 1'b0, r_ok = 1'b0;
        always_ff @(posedge clk_sys) begin
            if (!dock_pad) begin
                l_ok <= 1'b0;
                r_ok <= 1'b0;
            end else begin
                if (near_centre(lx) && near_centre(ly)) l_ok <= 1'b1;
                if (near_centre(rx) && near_centre(ry)) r_ok <= 1'b1;
            end
        end
        // unsigned (centre 128) to MiSTer's signed: invert the top bit
        wire [15:0] l_analog = l_ok ? {~ly[7], ly[6:0], ~lx[7], lx[6:0]} : 16'd0;
        wire [15:0] r_analog = r_ok ? {~ry[7], ry[6:0], ~rx[7], rx[6:0]} : 16'd0;
        wire  [7:0] paddle   = dock_pad ? trig1[15:8] : 8'd0;

        wire [15:0] hydra_stick;
        wire  [7:0] hydra_pedal;

        g1_hydra_controls u_hydra_ctl
        (
            .clk        (clk_sys),
            .rst_n      (rst_n),
            .frame_tick (frame_tick),
            .dpad       (joystick_0[3:0]),
            .pedal_btn  (joystick_0[9]),
            .l_analog   (l_analog),
            .r_analog   (r_analog),
            .paddle     (paddle),
            .stick      (hydra_stick),
            .pedal      (hydra_pedal)
        );

        g1_adc0809 u_adc
        (
            .clk         (clk_sys),
            .rst_n       (rst_n),
            .stick       (hydra_stick),
            .pedal       (hydra_pedal),
            .sensitivity (sens_q),
            .chan_sel    (adc_chan_sel),
            .start       (adc_start && has_adc),
            .data        (adc_data),
            .eoc         (adc_eoc)
        );
    end else begin : no_adc
        assign adc_data = 8'd0;
        assign adc_eoc  = 1'b0;
    end endgenerate

    //========================================================================
    //  The board
    //========================================================================
    wire [10:0] pal_addr;
    wire [15:0] pal_din, pal_dout;
    wire        pal_wr_hi, pal_wr_lo;

    wire [14:0] vram_addr, vram_din_addr;
    wire [15:0] vram_din, vram_dout;
    wire        vram_we;

    wire [2:0]  rle_ctrl;
    wire        rle_ctrl_wr;
    wire [15:0] rle_cmd, rle_objram_w0;
    wire        rle_cmd_wr;

    wire        vblank_rise;
    wire        vblank_rise_g = vblank_rise & ~pause_freeze;
    wire        cpu_as_n;
    wire        snd_resp_rd;

    wire [13:0] xram_addr;
    wire [15:0] xram_din, xram_dout;
    wire  [1:0] xram_be;
    wire        xram_rd, xram_wr, xram_have;

    // diagnostics for the Status Boxes
    wire [23:1] dbg_cpu_addr;
    wire        dbg_unmapped;
    wire  [7:0] dbg_hit;
    wire [15:0] dbg_wd_count;
    wire [23:1] dbg_wd_addr;
    wire [15:0] dbg_iack_cnt;

    g1_top u_board
    (
        .clk             (clk_sys),
        .rst_n           (rst_n),
        .ce_cpu_p1       (ce_cpu_p1),
        .ce_cpu_p2       (ce_cpu_p2),
        .ce_pix          (ce_pix_b),

        .cfg             (cfg),
        .disable_wd      (1'b0),
        // the boot probes describe the board since its last release from reset
        .dbg_clr         (~rst_n),
        .rd_probe_rearm  (load_clear),
        .force_bootleg   (1'b0),
        .cpu_fast        (1'b0),
        .cpu_ram_fit     (1'b1),

        .vblank_rise     (vblank_rise_g),

        .in0             (in0),
        .in1             (in1),
        .adc_data        (adc_data),
        .adc_eoc         (adc_eoc),
        .adc_chan_sel    (adc_chan_sel),
        .adc_start       (adc_start),

        .rom_addr        (cpu_rom_addr),
        .rom_req         (cpu_rom_req),
        .rom_dout        (cpu_rom_dout),
        .rom_ack         (cpu_rom_ack_68k),

        .pal_addr        (pal_addr),
        .pal_din         (pal_din),
        .pal_wr_hi       (pal_wr_hi),
        .pal_wr_lo       (pal_wr_lo),
        .pal_dout        (pal_dout),

        .vram_snoop_addr     (vram_addr),
        .vram_snoop_din_addr (vram_din_addr),
        .vram_snoop_din      (vram_din),
        .vram_snoop_we       (vram_we),
        .vram_snoop_dout     (vram_dout),

        .snd_cmd         (snd_cmd),
        .snd_cmd_wr      (snd_cmd_wr),
        .snd_reset       (snd_reset),
        .snd_resp_rd     (snd_resp_rd),
        .snd_resp        (snd_resp),
        .snd_int         (snd_int),
        .snd_ready       (snd_ready),

        .rle_ctrl        (rle_ctrl),
        .rle_ctrl_wr     (rle_ctrl_wr),
        .rle_cmd         (rle_cmd),
        .rle_cmd_wr      (rle_cmd_wr),
        .rle_objram_w0   (rle_objram_w0),

        .xram_addr       (xram_addr),
        .xram_din        (xram_din),
        .xram_be         (xram_be),
        .xram_rd         (xram_rd),
        .xram_wr         (xram_wr),
        .xram_dout       (xram_dout),
        .xram_have       (xram_have),
        .cpu_as_n_o      (),

        .nv_fill         (pll_locked),
        .nv_clk          (nv_clk),
        .nv_addr         (nv_addr),
        .nv_we           (nv_we),
        .nv_din          (nv_din),
        .nv_dout         (nv_dout),
        .nv_dirty        (),

        .dbg_cpu_addr    (dbg_cpu_addr),
        .dbg_cpu_as_n    (cpu_as_n),
        .dbg_unmapped    (dbg_unmapped),
        .dbg_hit         (dbg_hit),
        .dbg_wd_count    (dbg_wd_count),
        .dbg_wd_addr     (dbg_wd_addr),
        .dbg_wd_sel      (),
        .dbg_iack_cnt    (dbg_iack_cnt),
        .dbg_ipl_seen    (),
        .dbg_trace       (),
        .dbg_rv_pk       (),
        .dbg_ra_pk       (),
        .dbg_ack_count   (),
        .dbg_cyc_count   ()
    );

    g1_sram u_sram
    (
        .clk        (clk_sys),
        .reset      (~pll_locked),
        .clear_done (sram_ready),
        .addr       (xram_addr),
        .din        (xram_din),
        .be         (xram_be),
        .rd         (xram_rd),
        .wr         (xram_wr),
        .as_n       (cpu_as_n),
        .dout       (xram_dout),
        .have       (xram_have),
        .sram_a     (sram_a),
`ifdef SRAM_SIM
        .sram_dq_i  (sram_dq_i),
        .sram_dq_o  (sram_dq_o),
        .sram_dq_oe (sram_dq_oe),
`else
        .sram_dq    (sram_dq),
`endif
        .sram_oe_n  (sram_oe_n),
        .sram_we_n  (sram_we_n),
        .sram_ub_n  (sram_ub_n),
        .sram_lb_n  (sram_lb_n)
    );

    //------------------------------------------------------------------------
    // Pause: when the Pocket's menu is open (Core Settings: Pause when menu
    // open), and from the Pause button (Pit Fighter: L1 on any of the three
    // pads), which toggles.
    //------------------------------------------------------------------------
    wire pause_btn = IS_PITFIGHT ? (joystick_0[9] | joystick_1[9] | joystick_2[9])
                                 : joystick_0[11];

    g1_pause u_pause
    (
        .clk       (clk_sys),
        .rst_n     (rst_n),
        .enable    (pmenu_s[2]),
        .osd_open  (menu_s[2]),
        .btn       (pause_btn),
        .cpu_as_n  (cpu_as_n),
        .cpu_ce    (ce_cpu_p1 | ce_cpu_p2),
        .request   (pause_request),
        .freeze    (pause_freeze)
    );

    //========================================================================
    //  JSA II sound board
    //========================================================================
    wire signed [15:0] audio_l, audio_r;

    g1_jsa2 u_jsa2
    (
        .clk                 (clk_sys),
        .rst_n               (rst_n),
        .board_reset         (snd_reset),
        .ce_6502             (ce_6502),
        .ce_ym               (ce_ym),
        .ce_oki              (ce_oki),

        .main_din            (snd_cmd),
        .main_wr             (snd_cmd_wr),
        .main_rd             (snd_resp_rd),
        .main_dout           (snd_resp),
        .main_irq            (snd_int),
        .main_to_sound_ready (snd_ready),

        .coin1               (coin_left),
        .coin2               (coin_right),
        .coin3               (1'b0),
        .self_test           (~service),

        .prog_addr           (jsa_prog_addr),
        .prog_req            (jsa_prog_req),
        .prog_dout           (cpu_rom_dout),
        .prog_ack            (jsa_prog_ack),

        .oki_addr            (oki_rom_addr),
        .oki_req             (oki_rom_req),
        .oki_dout            (oki_rom_dout),
        .oki_ack             (oki_rom_ack),

        .audio_l             (audio_l),
        .audio_r             (audio_r)
    );

    //========================================================================
    //  Video
    //========================================================================
    wire [PAL_AW-1:0] pal_index;
    wire [7:0] pal_r, pal_g, pal_b;
    wire hblank, vblank, hsync, vsync, de;
    wire [8:0] vis_x, mo_x;
    wire [7:0] vis_y, mo_y;
    wire [9:0] mo_index;

    wire [14:0] rle_vaddr;
    wire        rle_vreq, rle_vack;
    wire [15:0] rle_vdin;
    wire        rle_vwe;

    g1_video u_video
    (
        .clk            (clk_sys),
        .rst_n          (rst_n),
        .ce_pix         (ce_pix_b),
        .pf_xoffset     (cfg.pf_xoffset),
        .mo_enable      (1'b1),

        .vram_addr      (vram_addr),
        .vram_dout      (vram_dout),
        .vram_din_addr  (vram_din_addr),
        .vram_din       (vram_din),
        .vram_we        (vram_we),
        .ext_vram_addr  (rle_vaddr),
        .ext_vram_req   (rle_vreq),
        .ext_vram_ack   (rle_vack),
        .ext_vram_din   (rle_vdin),
        .ext_vram_we    (rle_vwe),

        .tile_rom_addr  (tile_rom_addr),
        .tile_rom_req   (tile_rom_req),
        .tile_rom_gnt   (tile_rom_gnt),
        .dbg_fetch_overruns (),
        .dbg_fetch_max  (),
        .tile_rom_dout  (tile_rom_dout),
        .tile_rom_ack   (tile_rom_ack),

        .mo_x           (mo_x),
        .mo_y           (mo_y),
        .mo_index       (mo_index),

        .pal_index      (pal_index),
        .dbg_al_ack     (),
        .dbg_pf_ack     (),
        .dbg_al_busy    (),
        .dbg_pf_busy    (),
        .dbg_map_nz     (),
        .dbg_map_word   (),

        .hblank         (hblank),
        .vblank         (vblank),
        .hsync          (hsync),
        .vsync          (vsync),
        .de             (de),
        .vblank_rise    (vblank_rise),
        .vis_x          (vis_x),
        .vis_y          (vis_y)
    );

    assign vblank_status = vblank;

    //========================================================================
    //  Motion objects
    //========================================================================
    wire render_busy;

    g1_rle u_rle
    (
        .clk           (clk_sys),
        .rst_n         (rst_n),
        .is_pitfight   (is_pitfight),
        .obj_count     (obj_count),
        .clip_left     ({1'b0, cfg.mo_left}),
        .clip_right    ({cfg.flags[2], cfg.mo_right}),
        .pcb_scale     (1'b1),

        .ctrl          (rle_ctrl),
        .ctrl_wr       (rle_ctrl_wr),
        .cmd           (rle_cmd),
        .cmd_wr        (rle_cmd_wr),
        .objram_word0  (rle_objram_w0),

        .vpos          (vblank ? 9'd240 : {1'b0, vis_y}),
        .vblank_rise   (vblank_rise_g),

        .vram_addr     (rle_vaddr),
        .vram_req      (rle_vreq),
        .vram_dout     (vram_dout),
        .vram_ack      (rle_vack),
        .vram_din      (rle_vdin),
        .vram_we       (rle_vwe),

        .rom_addr      (rle_rom_addr),
        .rom_req       (rle_rom_req),
        .rom_dout      (rle_rom_dout),
        .rom_ack       (rle_rom_ack),

        .load_active   (loading),
        .load_rst_n    (~load_clear),
        .load_addr     (ldr_addr),
        .load_data     (ldr_din),
        .load_we       (ldr_we),
        .load_complete (pf_pending),

        .disp_x        (mo_x),
        .disp_y        (mo_y),
        .disp_index    (mo_index),

        .prescan_busy  (prescan_busy),
        .render_busy   (render_busy),
        .stat_valid    (),
        .stat_null     (),
        .stat_max_w    (),
        .stat_max_h    ()
    );

    //========================================================================
    //  Palette
    //========================================================================
    g1_palette u_palette
    (
        .clk       (clk_sys),
        .curve_mame(pal_s[2]),
        .cpu_addr  (pal_addr),
        .cpu_din   (pal_din),
        .cpu_wr_hi (pal_wr_hi),
        .cpu_wr_lo (pal_wr_lo),
        .cpu_dout  (pal_dout),
        .vid_index (pal_index),
        .vid_r     (pal_r),
        .vid_g     (pal_g),
        .vid_b     (pal_b),
        .vid_raw   ()
    );

    //========================================================================
    //  The picture: the board's, or black frames with the board's timing
    //  while it is held in reset (so the scaler stays locked), with the
    //  Status Boxes on top when asked for (debug builds: STATUS_BOXES)
    //========================================================================
    // A free-running pixel enable and raster for the frames sent while the
    // board is held (g1_ce's enables stop in reset).
    //
    // In reset, g1_ce's divider is held at 0 and the board's raster at (0, 0):
    // released at edge R, its first pixel enable is at R+1 and every 8 clocks
    // after. So the release comes 7 clocks after the idle raster wraps to
    // (0, 0) (idl_div 7 with the idle counters at 0): the board's next enable
    // and its counters are then exactly the idle raster's next.
    logic [2:0] idl_div = 3'd0;
    always_ff @(posedge clk_sys) idl_div <= idl_div + 3'd1;
    wire ce_idl = (idl_div == 3'd0);

    wire [HCNT_W-1:0] idl_hcnt;
    wire [VCNT_W-1:0] idl_vcnt;
    assign release_ok = (idl_div == 3'd7) && (idl_hcnt == '0) && (idl_vcnt == '0);

    wire idl_hb, idl_vb, idl_hs, idl_vs, idl_de;
    wire [8:0] idl_x;
    wire [7:0] idl_y;
    wire idl_frame;

    g1_video_timing u_idle
    (
        .clk         (clk_sys),
        .rst_n       (pll_locked),
        .ce_pix      (ce_idl),
        .hcnt        (idl_hcnt),
        .vcnt        (idl_vcnt),
        .hblank      (idl_hb),
        .vblank      (idl_vb),
        .hsync       (idl_hs),
        .vsync       (idl_vs),
        .de          (idl_de),
        .line_start  (),
        .frame_start (),
        .vblank_rise (idl_frame),
        .vblank_fall (),
        .vis_x       (idl_x),
        .vis_y       (idl_y)
    );

    logic held = 1'b1;                     // the picture comes from the idle raster
    always_ff @(posedge clk_sys) held <= ~rst_n;

    assign ce_pix = held ? ce_idl : ce_pix_b;

    // Status Boxes (debug builds only, STATUS_BOXES = 1): on when asked for
    // (Core Settings), and by themselves once the board has been held for 3 s
    // after the host released the core (a load or boot that never ends: the
    // Pocket shows its own screen while it loads the slots; after the release
    // the SDRAM self-test takes about 0.6 s). With STATUS_BOXES = 0 the panel is
    // never selected, so the panel and everything below that only feeds it are
    // removed by synthesis.
    logic [7:0] held_frames = 8'd0;
    always_ff @(posedge clk_sys)
        if (!held || !run_s[2]) held_frames <= 8'd0;
        else if (idl_frame && held_frames != 8'd180) held_frames <= held_frames + 8'd1;
    wire show_status = (STATUS_BOXES != 0) && (stat_s[2] || (held && held_frames == 8'd180));

    // ---- what the boxes show (docs/POCKET_PORT.md, "Status Boxes") ----
    // per-frame activity, and the 68000's address at the start of the frame
    logic [1:0] act_cyc, act_iack;      // [0] this frame, [1] the last frame
    logic [15:0] iack_d;
    logic [7:0]  frame_a;
    logic        cpu_as_n_d;
    wire  frame_evt = held ? idl_frame : vblank_rise;
    always_ff @(posedge clk_sys) begin
        cpu_as_n_d <= cpu_as_n;
        iack_d     <= dbg_iack_cnt;
        if (frame_evt) begin
            act_cyc  <= {act_cyc[0],  1'b0};
            act_iack <= {act_iack[0], 1'b0};
            frame_a  <= dbg_cpu_addr[23:16];
        end else begin
            if (cpu_as_n_d && !cpu_as_n)     act_cyc[0]  <= 1'b1;
            if (dbg_iack_cnt != iack_d)      act_iack[0] <= 1'b1;
        end
    end

    logic dbg_unmapped_seen = 1'b0;
    always_ff @(posedge clk_sys)
        if (!rst_n) dbg_unmapped_seen <= 1'b0;
        else if (dbg_unmapped) dbg_unmapped_seen <= 1'b1;

    logic [2:0] sdram_ready_ss;
    always_ff @(posedge clk_sys) sdram_ready_ss <= {sdram_ready_ss[1:0], sdram_ready};
    wire sdram_ready_s = sdram_ready_ss[2];

    // rows 2-4 read most significant bit on the left (box 0)
    function automatic [7:0] bitrev8(input [7:0] v);
        for (int i = 0; i < 8; i++) bitrev8[i] = v[7 - i];
    endfunction
    function automatic [15:0] bitrev16(input [15:0] v);
        for (int i = 0; i < 16; i++) bitrev16[i] = v[15 - i];
    endfunction

    wire [15:0] st_row0 = {
        act_iack[1],                 // 15 IRQ acknowledged last frame
        act_cyc[1],                  // 14 68000 bus cycles last frame
        rst_n,                       // 13 board running
        st_result,                   // 12 SDRAM self-test passed
        st_ran,                      // 11 SDRAM self-test done
        sram_ready,                  // 10 SRAM cleared
        run_s[2],                    //  9 host released the core
        rom_loaded,                  //  8 ROM loaded
        fifo_overflow,               //  7 loader FIFO overflowed
        hdr_bad,                     //  6 ROM header bad
        loading | rom_loaded,        //  5 ROM header good
        done_s[2],                   //  4 host: slots complete
        nvs_s[2],                    //  3 save slot data received
        got_data,                    //  2 ROM slot data received
        sdram_ready_s,               //  1 SDRAM out of power-up
        pll_locked                   //  0 PLL locked
    };
    wire [15:0] st_row1 = {
        prescan_busy,                // 15 RLE prescan running
        wrong_game,                  // 14 the ROM is for the other game
        st_best_valid,               // 13 self-test found a best setting
        cap_sel,                     // 12:10 SDRAM capture setting
        dbg_unmapped_seen,           //  9 unmapped access seen
        dbg_wd_count != 16'd0,       //  8 the watchdog has reset the 68000
        dbg_hit                      //  7:0 boot: palette, watchdog, IRQ ack, RLE ctrl,
                                     //      sound command, EEPROM, IN0, work RAM
    };
    wire [15:0] st_row2 = { bitrev8(dbg_wd_count != 16'd0 ? dbg_wd_addr[23:16] : 8'h00), bitrev8(frame_a) };
    wire [15:0] st_row3 = bitrev16(first_word[31:16]);
    wire [15:0] st_row4 = bitrev16(first_word[15:0]);

    wire        stat_on;
    wire [23:0] stat_rgb;

    g1_pocket_status u_status
    (
        .clk   (clk_sys),
        .frame (frame_evt),
        .x     (held ? idl_x : vis_x),
        .y     (held ? idl_y : vis_y),
        .row0  (st_row0),
        .row1  (st_row1),
        .row2  (st_row2),
        .row3  (st_row3),
        .row4  (st_row4),
        .on    (stat_on),
        .rgb   (stat_rgb)
    );

    // The picture, as the MiSTer's arcade_video takes it: colour, blanking and
    // syncs sampled together on the pixel enable. The colour is zero outside
    // the active area: the Pocket's scaler reads RGB during blanking as
    // commands.
    wire        b_de  = held ? idl_de : ~(hblank | vblank);
    wire        b_hs  = held ? idl_hs : hsync;
    wire        b_vs  = held ? idl_vs : vsync;
    wire [23:0] b_rgb = (show_status && stat_on) ? stat_rgb :
                        held                     ? 24'd0    : {pal_r, pal_g, pal_b};

    always_ff @(posedge clk_sys)
        if (ce_pix) begin
            vid_rgb <= b_de ? b_rgb : 24'd0;
            vid_de  <= b_de;
            vid_hs  <= b_hs;
            vid_vs  <= b_vs;
        end

    //========================================================================
    //  Audio (faded out while paused; the board is mono)
    //========================================================================
    wire signed [15:0] audio_l_f, audio_r_f;

    g1_audio_fade u_audio_fade
    (
        .clk   (clk_sys),
        .mute  (pause_request),
        .in_l  (audio_l),
        .in_r  (audio_r),
        .out_l (audio_l_f),
        .out_r (audio_r_f)
    );

    assign audio = audio_l_f;

endmodule

`default_nettype wire
