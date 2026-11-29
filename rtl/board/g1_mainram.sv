//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_mainram.sv -- 64 KB work RAM at $FF0000-$FFFFFF: the lower half
//
//  Pocket version of the MiSTer core's g1_mainram.sv (build 165). The MiSTer
//  keeps the whole 64 KB in block RAM plus a second copy of the lower half for
//  the video side (96 M10K). The Pocket's FPGA has 308 M10K in all, so:
//
//    $FF0000-$FF7FFF  here, one true dual-port M10K RAM (32 M10K)
//                     port A: the 68000 (read/write, byte lanes) and the RLE
//                             CHECKSUM write-back (word)
//                     port B: the video side (read only)
//    $FF8000-$FFFFFF  the Pocket's SRAM (rtl/pocket/g1_sram.sv, through
//                     g1_top's xram_* port); writes there are ignored here
//
//  What lives where, as on the board:
//    $FF0000-$FF0FFF  MO object RAM   (256 objects x 8 words)
//    $FF1000-$FF1FFF  work RAM
//    $FF2000-$FF2001  MO command latch (also readable as ordinary RAM)
//    $FF2002-$FF3FFF  work RAM
//    $FF4000-$FF5FFF  Playfield tile RAM (64 x 64 words)
//    $FF6000-$FF6FFF  Alpha tile RAM (64 x 32 words)
//    $FF7000-$FFFFFF  work RAM
//  The video side reads only $FF0000-$FF6FFF, all in the lower half.
//
//  The RAM is an explicit altsyncram: inferred, the MiSTer code's port A
//  returns the old word on a write, which an M10K cannot do in true dual-port
//  mode, and Quartus builds two copies (64 M10K). Here port A gives the new
//  data on a write (the 68000 ignores the data bus on a write cycle) and port
//  B, as before, the old word when the CPU writes the word video reads in the
//  same clock (mixed-port "old data", supported by the M10K with one clock).
//
//  Port A has one address. In a clock where the CHECKSUM write-back takes it
//  (Pit Fighter's ROM test, at most every other clock) the CPU's read word is
//  held from the clock before; the 68000 is waiting on the command then, and
//  a read cycle lasts many clocks, so the word it samples is the right one.
//
//  Power-up contents are zero, as the MiSTer's block RAM.
//
//  Clock domain: clk_sys (both ports)
//============================================================================

`default_nettype none

module g1_mainram (
    input  wire         clk,

    // ---- Port A: 68000 ----
    input  wire [14:0]  cpu_addr,   // word address, 0..32767 (bit 14: upper half, not here)
    input  wire [15:0]  cpu_din,
    input  wire         cpu_wr_hi,  // UDS-qualified write, D[15:8]
    input  wire         cpu_wr_lo,  // LDS-qualified write, D[7:0]
    output logic [15:0] cpu_dout,   // lower half only

    // ---- Port A write override: RLE checksum write-back ----
    // Priority over the CPU; word-wide; lower half only (object RAM)
    input  wire [14:0]  ext_addr,
    input  wire [15:0]  ext_din,
    input  wire         ext_we,

    // ---- Port B: video / RLE engine, read-only ----
    input  wire [14:0]  vid_addr,
    output logic [15:0] vid_dout
);

    wire        cpu_lo_half = !cpu_addr[14];
    wire        cpu_we      = (cpu_wr_hi | cpu_wr_lo) && cpu_lo_half;

    wire [13:0] a_addr = ext_we ? ext_addr[13:0] : cpu_addr[13:0];
    wire [15:0] a_data = ext_we ? ext_din         : cpu_din;
    wire  [1:0] a_be   = ext_we ? 2'b11           : {cpu_wr_hi, cpu_wr_lo};
    wire        a_we   = ext_we | cpu_we;

    wire [15:0] q_a, q_b;

    altsyncram #(
        .operation_mode                     ("BIDIR_DUAL_PORT"),
        .intended_device_family             ("Cyclone V"),
        .lpm_type                           ("altsyncram"),
        .ram_block_type                     ("M10K"),
        .width_a                            (16),
        .widthad_a                          (14),
        .numwords_a                         (16384),
        .width_b                            (16),
        .widthad_b                          (14),
        .numwords_b                         (16384),
        .width_byteena_a                    (2),
        .width_byteena_b                    (1),
        .byte_size                          (8),
        .address_reg_b                      ("CLOCK0"),
        .indata_reg_b                       ("CLOCK0"),
        .wrcontrol_wraddress_reg_b          ("CLOCK0"),
        .byteena_reg_b                      ("CLOCK0"),
        .outdata_reg_a                      ("UNREGISTERED"),
        .outdata_reg_b                      ("UNREGISTERED"),
        .outdata_aclr_a                     ("NONE"),
        .outdata_aclr_b                     ("NONE"),
        .clock_enable_input_a               ("BYPASS"),
        .clock_enable_input_b               ("BYPASS"),
        .clock_enable_output_a              ("BYPASS"),
        .clock_enable_output_b              ("BYPASS"),
        .read_during_write_mode_port_a      ("NEW_DATA_NO_NBE_READ"),
        .read_during_write_mode_port_b      ("NEW_DATA_NO_NBE_READ"),
        .read_during_write_mode_mixed_ports ("OLD_DATA"),
        .power_up_uninitialized             ("FALSE")
    ) u_ram (
        .clock0     (clk),
        .clock1     (1'b1),
        .address_a  (a_addr),
        .data_a     (a_data),
        .byteena_a  (a_be),
        .wren_a     (a_we),
        .q_a        (q_a),
        .address_b  (vid_addr[13:0]),
        .data_b     (16'd0),
        .byteena_b  (1'b1),
        .wren_b     (1'b0),
        .q_b        (q_b)
    );

    // The CPU's word: q_a, except in the clock after the write-back had the
    // port, when the word from the clock before is held.
    logic        ext_d;
    logic [15:0] cpu_q_hold;
    always_ff @(posedge clk) begin
        ext_d <= ext_we;
        if (!ext_d) cpu_q_hold <= q_a;
    end

    assign cpu_dout = ext_d ? cpu_q_hold : q_a;
    assign vid_dout = q_b;

endmodule

`default_nettype wire
