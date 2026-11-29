//
// User core top-level
//
// Instantiated by the real top-level: apf_top
//

`default_nettype none

module core_top (

//
// physical connections
//

///////////////////////////////////////////////////
// clock inputs 74.25mhz. not phase aligned, so treat these domains as asynchronous

input   wire            clk_74a, // mainclk1
input   wire            clk_74b, // mainclk1 

///////////////////////////////////////////////////
// cartridge interface
// switches between 3.3v and 5v mechanically
// output enable for multibit translators controlled by pic32

// GBA AD[15:8]
inout   wire    [7:0]   cart_tran_bank2,
output  wire            cart_tran_bank2_dir,

// GBA AD[7:0]
inout   wire    [7:0]   cart_tran_bank3,
output  wire            cart_tran_bank3_dir,

// GBA A[23:16]
inout   wire    [7:0]   cart_tran_bank1,
output  wire            cart_tran_bank1_dir,

// GBA [7] PHI#
// GBA [6] WR#
// GBA [5] RD#
// GBA [4] CS1#/CS#
//     [3:0] unwired
inout   wire    [7:4]   cart_tran_bank0,
output  wire            cart_tran_bank0_dir,

// GBA CS2#/RES#
inout   wire            cart_tran_pin30,
output  wire            cart_tran_pin30_dir,
// when GBC cart is inserted, this signal when low or weak will pull GBC /RES low with a special circuit
// the goal is that when unconfigured, the FPGA weak pullups won't interfere.
// thus, if GBC cart is inserted, FPGA must drive this high in order to let the level translators
// and general IO drive this pin.
output  wire            cart_pin30_pwroff_reset,

// GBA IRQ/DRQ
inout   wire            cart_tran_pin31,
output  wire            cart_tran_pin31_dir,

// infrared
input   wire            port_ir_rx,
output  wire            port_ir_tx,
output  wire            port_ir_rx_disable, 

// GBA link port
inout   wire            port_tran_si,
output  wire            port_tran_si_dir,
inout   wire            port_tran_so,
output  wire            port_tran_so_dir,
inout   wire            port_tran_sck,
output  wire            port_tran_sck_dir,
inout   wire            port_tran_sd,
output  wire            port_tran_sd_dir,
 
///////////////////////////////////////////////////
// cellular psram 0 and 1, two chips (64mbit x2 dual die per chip)

output  wire    [21:16] cram0_a,
inout   wire    [15:0]  cram0_dq,
input   wire            cram0_wait,
output  wire            cram0_clk,
output  wire            cram0_adv_n,
output  wire            cram0_cre,
output  wire            cram0_ce0_n,
output  wire            cram0_ce1_n,
output  wire            cram0_oe_n,
output  wire            cram0_we_n,
output  wire            cram0_ub_n,
output  wire            cram0_lb_n,

output  wire    [21:16] cram1_a,
inout   wire    [15:0]  cram1_dq,
input   wire            cram1_wait,
output  wire            cram1_clk,
output  wire            cram1_adv_n,
output  wire            cram1_cre,
output  wire            cram1_ce0_n,
output  wire            cram1_ce1_n,
output  wire            cram1_oe_n,
output  wire            cram1_we_n,
output  wire            cram1_ub_n,
output  wire            cram1_lb_n,

///////////////////////////////////////////////////
// sdram, 512mbit 16bit

output  wire    [12:0]  dram_a,
output  wire    [1:0]   dram_ba,
inout   wire    [15:0]  dram_dq,
output  wire    [1:0]   dram_dqm,
output  wire            dram_clk,
output  wire            dram_cke,
output  wire            dram_ras_n,
output  wire            dram_cas_n,
output  wire            dram_we_n,

///////////////////////////////////////////////////
// sram, 1mbit 16bit

output  wire    [16:0]  sram_a,
inout   wire    [15:0]  sram_dq,
output  wire            sram_oe_n,
output  wire            sram_we_n,
output  wire            sram_ub_n,
output  wire            sram_lb_n,

///////////////////////////////////////////////////
// vblank driven by dock for sync in a certain mode

input   wire            vblank,

///////////////////////////////////////////////////
// i/o to 6515D breakout usb uart

output  wire            dbg_tx,
input   wire            dbg_rx,

///////////////////////////////////////////////////
// i/o pads near jtag connector user can solder to

output  wire            user1,
input   wire            user2,

///////////////////////////////////////////////////
// RFU internal i2c bus 

inout   wire            aux_sda,
output  wire            aux_scl,

///////////////////////////////////////////////////
// RFU, do not use
output  wire            vpll_feed,


//
// logical connections
//

///////////////////////////////////////////////////
// video, audio output to scaler
output  wire    [23:0]  video_rgb,
output  wire            video_rgb_clock,
output  wire            video_rgb_clock_90,
output  wire            video_de,
output  wire            video_skip,
output  wire            video_vs,
output  wire            video_hs,
    
output  wire            audio_mclk,
input   wire            audio_adc,
output  wire            audio_dac,
output  wire            audio_lrck,

///////////////////////////////////////////////////
// bridge bus connection
// synchronous to clk_74a
output  wire            bridge_endian_little,
input   wire    [31:0]  bridge_addr,
input   wire            bridge_rd,
output  reg     [31:0]  bridge_rd_data,
input   wire            bridge_wr,
input   wire    [31:0]  bridge_wr_data,

///////////////////////////////////////////////////
// controller data
// 
// key bitmap:
//   [0]    dpad_up
//   [1]    dpad_down
//   [2]    dpad_left
//   [3]    dpad_right
//   [4]    face_a
//   [5]    face_b
//   [6]    face_x
//   [7]    face_y
//   [8]    trig_l1
//   [9]    trig_r1
//   [10]   trig_l2
//   [11]   trig_r2
//   [12]   trig_l3
//   [13]   trig_r3
//   [14]   face_select
//   [15]   face_start
//   [31:28] type
// joy values - unsigned
//   [ 7: 0] lstick_x
//   [15: 8] lstick_y
//   [23:16] rstick_x
//   [31:24] rstick_y
// trigger values - unsigned
//   [ 7: 0] ltrig
//   [15: 8] rtrig
//
input   wire    [31:0]  cont1_key,
input   wire    [31:0]  cont2_key,
input   wire    [31:0]  cont3_key,
input   wire    [31:0]  cont4_key,
input   wire    [31:0]  cont1_joy,
input   wire    [31:0]  cont2_joy,
input   wire    [31:0]  cont3_joy,
input   wire    [31:0]  cont4_joy,
input   wire    [15:0]  cont1_trig,
input   wire    [15:0]  cont2_trig,
input   wire    [15:0]  cont3_trig,
input   wire    [15:0]  cont4_trig
    
);

// not using the IR port, so turn off both the LED, and
// disable the receive circuit to save power
assign port_ir_tx = 0;
assign port_ir_rx_disable = 1;

// bridge endianness
assign bridge_endian_little = 0;

// cart is unused, so set all level translators accordingly
// directions are 0:IN, 1:OUT
assign cart_tran_bank3 = 8'hzz;
assign cart_tran_bank3_dir = 1'b0;
assign cart_tran_bank2 = 8'hzz;
assign cart_tran_bank2_dir = 1'b0;
assign cart_tran_bank1 = 8'hzz;
assign cart_tran_bank1_dir = 1'b0;
assign cart_tran_bank0 = 4'hf;
assign cart_tran_bank0_dir = 1'b1;
assign cart_tran_pin30 = 1'b0;      // reset or cs2, we let the hw control it by itself
assign cart_tran_pin30_dir = 1'bz;
assign cart_pin30_pwroff_reset = 1'b0;  // hardware can control this
assign cart_tran_pin31 = 1'bz;      // input
assign cart_tran_pin31_dir = 1'b0;  // input

// link port is unused, set to input only to be safe
// each bit may be bidirectional in some applications
assign port_tran_so = 1'bz;
assign port_tran_so_dir = 1'b0;     // SO is output only
assign port_tran_si = 1'bz;
assign port_tran_si_dir = 1'b0;     // SI is input only
assign port_tran_sck = 1'bz;
assign port_tran_sck_dir = 1'b0;    // clock direction can change
assign port_tran_sd = 1'bz;
assign port_tran_sd_dir = 1'b0;     // SD is input and not used

// tie off the rest of the pins we are not using
assign cram0_a = 'h0;
assign cram0_dq = {16{1'bZ}};
assign cram0_clk = 0;
assign cram0_adv_n = 1;
assign cram0_cre = 0;
assign cram0_ce0_n = 1;
assign cram0_ce1_n = 1;
assign cram0_oe_n = 1;
assign cram0_we_n = 1;
assign cram0_ub_n = 1;
assign cram0_lb_n = 1;

assign cram1_a = 'h0;
assign cram1_dq = {16{1'bZ}};
assign cram1_clk = 0;
assign cram1_adv_n = 1;
assign cram1_cre = 0;
assign cram1_ce0_n = 1;
assign cram1_ce1_n = 1;
assign cram1_oe_n = 1;
assign cram1_we_n = 1;
assign cram1_ub_n = 1;
assign cram1_lb_n = 1;

// the SRAM is used: work RAM $FF8000-$FFFFFF (rtl/pocket/g1_sram.sv)

assign dbg_tx = 1'bZ;
assign user1 = 1'bZ;
assign aux_scl = 1'bZ;
assign vpll_feed = 1'bZ;


//
// Atari G1 for the Analogue Pocket
//
// clk_74a: the framework's bridge, the save slot and Core Settings
// (pocket_nvram), the ROM loader's FIFO input and the audio I2S. clk_sys
// (57.27 MHz) and clk_ram (114.55 MHz, 2 x clk_sys) from one PLL: the whole G1
// (rtl/pocket/g1_pocket.sv) as on the MiSTer. The ROM set arrives as data slot
// 0 (data.json; tools/pocket_rom_pack.py), the EEPROM as data slot 1.
//
// One game per bitstream, chosen by the Quartus revision's macro:
//   AtariG1_Hydra     G1_GAME_HYDRA=1
//   AtariG1_PitFight  G1_GAME_PITFIGHT=1
// A debug build adds G1_STATUS_BOXES=1 (the Status Boxes); production builds
// have none.
//

`ifdef G1_GAME_HYDRA
localparam integer G1_GAME = 0;        // Hydra
`else
localparam integer G1_GAME = 1;        // Pit Fighter (G1_GAME_PITFIGHT; also with no macro)
`endif
`ifdef G1_STATUS_BOXES
localparam integer G1_STATUS = 1;      // debug build: the Status Boxes
`else
localparam integer G1_STATUS = 0;      // production: no Status Boxes
`endif

// ---------------------------------------------------------------------------
// clocks
// ---------------------------------------------------------------------------
    wire            clk_sys;                // 57.272727 MHz: the board's 14.318 MHz x 4
    wire            clk_ram;                // 114.545454 MHz: the SDRAM controller
    wire            clk_ram_ps;             // 114.545454 MHz, 6002 ps later: the SDRAM's clock pin
    wire            pll_core_locked;
    wire            pll_core_locked_s;      // in clk_74a
    wire            pll_core_locked_sys;    // in clk_sys

synch_3 s01(pll_core_locked, pll_core_locked_s, clk_74a);
synch_3 s02(pll_core_locked, pll_core_locked_sys, clk_sys);

mf_pllg1 mp1 (
    .refclk         ( clk_74a ),
    .rst            ( 1'b0 ),
    .outclk_0       ( clk_sys ),
    .outclk_1       ( clk_ram ),
    .outclk_2       ( clk_ram_ps ),
    .locked         ( pll_core_locked )
);

assign dram_clk = clk_ram_ps;

// ---------------------------------------------------------------------------
// bridge: host commands
// ---------------------------------------------------------------------------
    wire            reset_n;                // driven by host commands: low until the data slots are in and the host says go
    wire    [31:0]  cmd_bridge_rd_data;

    // Boot and Setup wait for the SDRAM's power-up sequence (286 us after the PLL
    // locks): the host may send the data slots once the core reports either, and the
    // bridge cannot be held off, so the SDRAM must be ready for the loader by then.
    // (The EEPROM's $FF fill, 36 us after the lock, is done long before.)
    wire            sdram_ready;            // clk_ram, from the SDRAM controller
    wire            sdram_ready_s;          // in clk_74a
synch_3 s04(sdram_ready, sdram_ready_s, clk_74a);

    wire            status_boot_done  = pll_core_locked_s & sdram_ready_s;
    wire            status_setup_done = pll_core_locked_s & sdram_ready_s;
    wire            status_running    = reset_n;

    wire            dataslot_requestread;
    wire    [15:0]  dataslot_requestread_id;
    wire            dataslot_requestread_ack = 1;
    wire            dataslot_requestread_ok = 1;

    wire            dataslot_requestwrite;
    wire    [15:0]  dataslot_requestwrite_id;
    wire    [31:0]  dataslot_requestwrite_size;
    wire            dataslot_requestwrite_ack = 1;
    wire            dataslot_requestwrite_ok = 1;

    wire            dataslot_update;
    wire    [15:0]  dataslot_update_id;
    wire    [31:0]  dataslot_update_size;

    wire            dataslot_allcomplete;

    wire     [31:0] rtc_epoch_seconds;
    wire     [31:0] rtc_date_bcd;
    wire     [31:0] rtc_time_bcd;
    wire            rtc_valid;

    wire            osnotify_inmenu;
    wire            savestate_start;
    wire            savestate_load;

    // the data slot size table, for the save slot's size (pocket_nvram)
    wire     [9:0]  datatable_addr;
    wire            datatable_wren;
    wire    [31:0]  datatable_data;
    wire    [31:0]  datatable_q;

// no save states and no target commands
core_bridge_cmd icb (

    .clk                ( clk_74a ),
    .reset_n            ( reset_n ),

    .bridge_endian_little   ( bridge_endian_little ),
    .bridge_addr            ( bridge_addr ),
    .bridge_rd              ( bridge_rd ),
    .bridge_rd_data         ( cmd_bridge_rd_data ),
    .bridge_wr              ( bridge_wr ),
    .bridge_wr_data         ( bridge_wr_data ),

    .status_boot_done       ( status_boot_done ),
    .status_setup_done      ( status_setup_done ),
    .status_running         ( status_running ),

    .dataslot_requestread       ( dataslot_requestread ),
    .dataslot_requestread_id    ( dataslot_requestread_id ),
    .dataslot_requestread_ack   ( dataslot_requestread_ack ),
    .dataslot_requestread_ok    ( dataslot_requestread_ok ),

    .dataslot_requestwrite      ( dataslot_requestwrite ),
    .dataslot_requestwrite_id   ( dataslot_requestwrite_id ),
    .dataslot_requestwrite_size ( dataslot_requestwrite_size ),
    .dataslot_requestwrite_ack  ( dataslot_requestwrite_ack ),
    .dataslot_requestwrite_ok   ( dataslot_requestwrite_ok ),

    .dataslot_update            ( dataslot_update ),
    .dataslot_update_id         ( dataslot_update_id ),
    .dataslot_update_size       ( dataslot_update_size ),

    .dataslot_allcomplete   ( dataslot_allcomplete ),

    .rtc_epoch_seconds      ( rtc_epoch_seconds ),
    .rtc_date_bcd           ( rtc_date_bcd ),
    .rtc_time_bcd           ( rtc_time_bcd ),
    .rtc_valid              ( rtc_valid ),

    .savestate_supported    ( 1'b0 ),
    .savestate_addr         ( 32'd0 ),
    .savestate_size         ( 32'd0 ),
    .savestate_maxloadsize  ( 32'd0 ),

    .savestate_start        ( savestate_start ),
    .savestate_start_ack    ( 1'b0 ),
    .savestate_start_busy   ( 1'b0 ),
    .savestate_start_ok     ( 1'b0 ),
    .savestate_start_err    ( 1'b0 ),

    .savestate_load         ( savestate_load ),
    .savestate_load_ack     ( 1'b0 ),
    .savestate_load_busy    ( 1'b0 ),
    .savestate_load_ok      ( 1'b0 ),
    .savestate_load_err     ( 1'b0 ),

    .osnotify_inmenu        ( osnotify_inmenu ),

    .target_dataslot_read       ( 1'b0 ),
    .target_dataslot_write      ( 1'b0 ),
    .target_dataslot_getfile    ( 1'b0 ),
    .target_dataslot_openfile   ( 1'b0 ),

    .target_dataslot_ack        ( ),
    .target_dataslot_done       ( ),
    .target_dataslot_err        ( ),

    .target_dataslot_id         ( 16'd0 ),
    .target_dataslot_slotoffset ( 32'd0 ),
    .target_dataslot_bridgeaddr ( 32'd0 ),
    .target_dataslot_length     ( 32'd0 ),

    .target_buffer_param_struct ( 32'd0 ),
    .target_buffer_resp_struct  ( 32'd0 ),

    .datatable_addr         ( datatable_addr ),
    .datatable_wren         ( datatable_wren ),
    .datatable_data         ( datatable_data ),
    .datatable_q            ( datatable_q )

);

// ---------------------------------------------------------------------------
// EEPROM save slot (data slot 1 at 0x20000000) and Core Settings (0x40000000)
// ---------------------------------------------------------------------------
    wire    [31:0]  nv_rd_data;
    wire     [8:0]  nv_addr;
    wire            nv_we;
    wire    [31:0]  nv_din, nv_dout;
    // settings, in clk_74a (g1_pocket synchronises them)
    wire            opt_service, opt_pal_mame, opt_pause_menu, opt_status, opt_reset_tgl;
    wire     [1:0]  opt_sens;

pocket_nvram nvram (
    .clk            ( clk_74a ),
    .bridge_addr    ( bridge_addr ),
    .bridge_rd      ( bridge_rd ),
    .bridge_wr      ( bridge_wr ),
    .bridge_wr_data ( bridge_wr_data ),
    .rd_data        ( nv_rd_data ),

    .nv_addr        ( nv_addr ),
    .nv_we          ( nv_we ),
    .nv_din         ( nv_din ),
    .nv_dout        ( nv_dout ),

    .dt_addr        ( datatable_addr ),
    .dt_wren        ( datatable_wren ),
    .dt_data        ( datatable_data ),
    .dt_q           ( datatable_q ),

    .svc_test       ( opt_service ),
    .pal_mame       ( opt_pal_mame ),
    .pause_menu     ( opt_pause_menu ),
    .sens           ( opt_sens ),
    .status_box     ( opt_status ),
    .reset_tgl      ( opt_reset_tgl )
);

// the save slot has been written (for the Status Boxes)
    reg             nv_seen = 1'b0;
always @(posedge clk_74a) if (nv_we) nv_seen <= 1'b1;

// bridge reads: the command block, the EEPROM for the save slot and the settings
always @(*) begin
    casex(bridge_addr)
    default: begin
        bridge_rd_data <= 0;
    end
    32'h20xxxxxx: begin
        bridge_rd_data <= nv_rd_data;
    end
    32'h40xxxxxx: begin
        bridge_rd_data <= nv_rd_data;
    end
    32'hF8xxxxxx: begin
        bridge_rd_data <= cmd_bridge_rd_data;
    end
    endcase
end

// ---------------------------------------------------------------------------
// ROM set: data slot 0 at bridge address 0x10000000 -> SDRAM
// ---------------------------------------------------------------------------
    wire    [24:0]  ldr_addr;
    wire    [15:0]  ldr_din;
    wire            ldr_we, ldr_ack;
    wire     [7:0]  cfg0, cfg1, cfg2, cfg3, cfg4, cfg5, cfg6, cfg7, cfg8;
    wire    [31:0]  img_len;
    wire            rom_loading, rom_loaded, hdr_bad, got_data, fifo_overflow;
    wire    [31:0]  first_word;

g1_pocket_dl #(.SLOT_HI(4'h1)) rom_dl (
    .clk_74a        ( clk_74a ),
    .bridge_wr      ( bridge_wr ),
    .bridge_addr    ( bridge_addr ),
    .bridge_wr_data ( bridge_wr_data ),
    .slots_complete ( dataslot_allcomplete ),

    .clk            ( clk_sys ),
    .reset          ( ~pll_core_locked_sys ),

    .sdr_addr       ( ldr_addr ),
    .sdr_din        ( ldr_din ),
    .sdr_we         ( ldr_we ),
    .sdr_ack        ( ldr_ack ),

    .cfg0 ( cfg0 ), .cfg1 ( cfg1 ), .cfg2 ( cfg2 ), .cfg3 ( cfg3 ), .cfg4 ( cfg4 ),
    .cfg5 ( cfg5 ), .cfg6 ( cfg6 ), .cfg7 ( cfg7 ), .cfg8 ( cfg8 ),
    .img_len        ( img_len ),
    .loading        ( rom_loading ),
    .rom_loaded     ( rom_loaded ),
    .hdr_bad        ( hdr_bad ),
    .first_word     ( first_word ),
    .got_data       ( got_data ),
    .fifo_overflow  ( fifo_overflow )
);

// ---------------------------------------------------------------------------
// the G1
// ---------------------------------------------------------------------------
    wire            ce_pix;
    wire    [23:0]  vid_rgb;
    wire            vid_de, vid_hs, vid_vs;
    wire signed [15:0] audio_sys;

g1_pocket #(.GAME(G1_GAME), .STATUS_BOXES(G1_STATUS)) g1 (
    .clk_sys        ( clk_sys ),
    .clk_ram        ( clk_ram ),
    .pll_locked     ( pll_core_locked_sys ),

    .run_req        ( reset_n ),
    .slots_complete ( dataslot_allcomplete ),
    .in_menu        ( osnotify_inmenu ),

    .ldr_addr       ( ldr_addr ),
    .ldr_din        ( ldr_din ),
    .ldr_we         ( ldr_we ),
    .ldr_ack        ( ldr_ack ),
    .ldr_cfg        ( {cfg0, cfg1, cfg2, cfg3, cfg4, cfg5, cfg6, cfg7, cfg8} ),
    .loading        ( rom_loading ),
    .rom_loaded     ( rom_loaded ),
    .hdr_bad        ( hdr_bad ),
    .got_data       ( got_data ),
    .first_word     ( first_word ),
    .fifo_overflow  ( fifo_overflow ),

    .opt_service    ( opt_service ),
    .opt_pal_mame   ( opt_pal_mame ),
    .opt_pause_menu ( opt_pause_menu ),
    .opt_sens       ( opt_sens ),
    .opt_status     ( opt_status ),
    .opt_reset_tgl  ( opt_reset_tgl ),

    .nv_clk         ( clk_74a ),
    .nv_addr        ( nv_addr ),
    .nv_we          ( nv_we ),
    .nv_din         ( nv_din ),
    .nv_dout        ( nv_dout ),
    .nv_seen        ( nv_seen ),

    .cont1_key      ( cont1_key ),
    .cont2_key      ( cont2_key ),
    .cont3_key      ( cont3_key ),
    .cont1_joy      ( cont1_joy ),
    .cont1_trig     ( cont1_trig ),

    .SDRAM_DQ       ( dram_dq ),
    .SDRAM_A        ( dram_a ),
    .SDRAM_BA       ( dram_ba ),
    .SDRAM_DQML     ( dram_dqm[0] ),
    .SDRAM_DQMH     ( dram_dqm[1] ),
    .SDRAM_nRAS     ( dram_ras_n ),
    .SDRAM_nCAS     ( dram_cas_n ),
    .SDRAM_nWE      ( dram_we_n ),
    .SDRAM_CKE      ( dram_cke ),
    .sdram_ready    ( sdram_ready ),

    .sram_a         ( sram_a ),
    .sram_dq        ( sram_dq ),
    .sram_oe_n      ( sram_oe_n ),
    .sram_we_n      ( sram_we_n ),
    .sram_ub_n      ( sram_ub_n ),
    .sram_lb_n      ( sram_lb_n ),

    .ce_pix         ( ce_pix ),
    .vid_rgb        ( vid_rgb ),
    .vid_de         ( vid_de ),
    .vid_hs         ( vid_hs ),
    .vid_vs         ( vid_vs ),

    .audio          ( audio_sys )
);

// ---------------------------------------------------------------------------
// video
//
// 336 x 240 at 7.159 MHz: one pixel per 8 clk_sys (ce_pix). The scaler gets a
// pixel clock made from clk_sys: video_rgb_clock rises with ce_pix and is high
// for 4 clocks; video_rgb_clock_90 is it 2 clocks later. The framework's output
// DDIO registers are clocked by video_rgb_clock (the high half of the colour on
// its rising edge, the low half on its falling edge), so the outputs here (vd_*)
// change 2 clocks after it rises: stable for 2 clocks (35 ns) either side of both
// of its edges, and of video_rgb_clock_90's, where the scaler samples. (The T-Unit
// port's scheme, at 8 clocks a pixel instead of 12.)
// hs and vs are one-pixel pulses at the start of the board's syncs. The vertical
// sync starts at the start of a line and the horizontal one 368 dots into it, so
// HS never comes within 3 pixels of VS (Analogue's rule). The colour is zero
// outside DE (g1_pocket.sv): the scaler reads RGB during blanking as commands.
// ---------------------------------------------------------------------------
    reg     [23:0]  vo_rgb = 24'd0;
    reg             vo_de  = 1'b0;
    reg             vo_vs  = 1'b0;
    reg             vo_hs  = 1'b0;
    reg             hs_q = 1'b0, vs_q = 1'b0;
    reg     [2:0]   vcnt = 3'd0;
    reg             vclk = 1'b0;
    reg     [1:0]   vclk_d = 2'd0;
    reg     [23:0]  vd_rgb = 24'd0;
    reg             vd_de = 1'b0, vd_vs = 1'b0, vd_hs = 1'b0;

always @(posedge clk_sys) begin
    vcnt   <= vcnt + 3'd1;
    if (vcnt == 3'd4) vclk <= 1'b0;   // high 4 clocks
    vclk_d <= {vclk_d[0], vclk};
    if (vcnt == 3'd2) begin           // 2 clocks after vclk rose
        vd_rgb <= vo_rgb;
        vd_de  <= vo_de;
        vd_vs  <= vo_vs;
        vd_hs  <= vo_hs;
    end

    if (ce_pix) begin
        vo_rgb <= vid_rgb;
        vo_de  <= vid_de;
        hs_q   <= vid_hs;
        vs_q   <= vid_vs;
        vo_vs  <= vid_vs & ~vs_q;
        vo_hs  <= vid_hs & ~hs_q;
        vclk   <= 1'b1;
        vcnt   <= 3'd1;
    end
end

assign video_rgb_clock    = vclk;
assign video_rgb_clock_90 = vclk_d[1];
assign video_rgb          = vd_rgb;
assign video_de           = vd_de;
assign video_skip         = 1'b0;
assign video_vs           = vd_vs;
assign video_hs           = vd_hs;

// ---------------------------------------------------------------------------
// audio: the mono sample averaged over each 48 kHz period and passed into the
// I2S generator's clock domain.
// clk_sys is 630/11 MHz, so 11 periods of 48 kHz are exactly 13,125 clocks: a
// period is 1193 or 1194 clocks (an accumulator adds 11 a clock and wraps at
// 13,125). The sum is scaled by 55/65536 (gain 1.001 at 1193.18 clocks).
// Pipelined (the sum, the multiply and the saturation each have a clock: in
// one clock they missed clk_sys at slow 0 C by 0.3 ns): the sample is
// registered first, and a period's result is ready 3 clocks after it closes,
// against 1193 between results.
// ---------------------------------------------------------------------------
    reg signed [15:0] aud_in = 16'sd0;
    reg     [13:0]  aud_frac = 14'd0;
    reg signed [26:0] aud_sum = 27'sd0;     // |sum| <= 1194 x 32768 < 2^26
    reg signed [26:0] aud_fin = 27'sd0;     // the closed period's sum
    reg signed [32:0] aud_scaled = 33'sd0;  // x 55: |x| < 2^32
    reg             aud_go1 = 1'b0, aud_go2 = 1'b0;
    reg     [15:0]  aud_hold = 16'd0;
    reg             aud_tgl = 1'b0;
    wire signed [26:0] aud_sum_n = aud_sum + {{11{aud_in[15]}}, aud_in};

always @(posedge clk_sys) begin
    aud_in  <= audio_sys;
    aud_go1 <= 1'b0;
    aud_go2 <= aud_go1;
    if (aud_frac >= 14'd13114) begin  // aud_frac + 11 >= 13125
        aud_frac <= aud_frac + 14'd11 - 14'd13125;
        aud_fin  <= aud_sum_n;
        aud_sum  <= 27'sd0;
        aud_go1  <= 1'b1;
    end else begin
        aud_frac <= aud_frac + 14'd11;
        aud_sum  <= aud_sum_n;
    end
    if (aud_go1) aud_scaled <= aud_fin * 33'sd55;
    if (aud_go2) begin
        // saturated: 1194 full-scale samples x 55 / 65536 is 1.002 of full scale
        aud_hold <= (aud_scaled[32:31] == 2'b00 || aud_scaled[32:31] == 2'b11) ? aud_scaled[31:16]
                  : aud_scaled[32] ? 16'h8000 : 16'h7FFF;
        aud_tgl  <= ~aud_tgl;
    end
end

assign audio_mclk = audgen_mclk;
assign audio_dac  = audgen_dac;
assign audio_lrck = audgen_lrck;

// MCLK = 12.288 MHz from a fractional accumulator on clk_74a
    reg         [21:0]  audgen_accum = 22'd0;
    reg                 audgen_mclk = 1'b0;
    parameter   [20:0]  CYCLE_48KHZ = 21'd122880 * 2;
always @(posedge clk_74a) begin
    audgen_accum <= audgen_accum + CYCLE_48KHZ;
    if(audgen_accum >= 21'd742500) begin
        audgen_mclk <= ~audgen_mclk;
        audgen_accum <= audgen_accum - 21'd742500 + CYCLE_48KHZ;
    end
end

// SCLK = 3.072 MHz (MCLK / 4)
    reg [1:0]   aud_mclk_divider = 2'd0;
    wire        audgen_sclk = aud_mclk_divider[1] /* synthesis keep*/;
always @(posedge audgen_mclk) begin
    aud_mclk_divider <= aud_mclk_divider + 1'b1;
end

// the sample into the sclk domain: the toggle is synchronised, the value
// (stable for 20 us after it changes) is copied on its edge
    reg         [2:0]   tgl_s = 3'd0;
    reg         [15:0]  aud_cap = 16'd0;
always @(negedge audgen_sclk) begin
    tgl_s <= {tgl_s[1:0], aud_tgl};
    if (tgl_s[2] ^ tgl_s[1]) aud_cap <= aud_hold;
end

// I2S: 32 bit clocks per channel, 16 data bits MSB first, the same sample on both
    reg     [4:0]   audgen_lrck_cnt = 5'd0;
    reg             audgen_lrck = 1'b0;
    reg             audgen_dac = 1'b0;
    reg     [15:0]  aud_sh = 16'd0;
always @(negedge audgen_sclk) begin
    audgen_dac <= (audgen_lrck_cnt < 5'd16) ? aud_sh[15] : 1'b0;
    if (audgen_lrck_cnt < 5'd16) aud_sh <= {aud_sh[14:0], 1'b0};
    audgen_lrck_cnt <= audgen_lrck_cnt + 1'b1;
    if(audgen_lrck_cnt == 31) begin
        audgen_lrck <= ~audgen_lrck;
        aud_sh      <= aud_cap;
    end
end

endmodule
