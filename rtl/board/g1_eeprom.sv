//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_eeprom.sv -- 2816 parallel EEPROM (2 K x 8) with unlock protection
//
//  CPU $FD8000-$FDFFFF, low byte only (MAME umask16 $00FF). Holds operator
//  settings and high scores.
//
//  MAME: EEPROM_2816 with lock_after_write(true). Writes are ignored unless
//  the CPU has first written anything to $F88000-$F8FFFF, and the lock re-arms
//  after each accepted write. This guards the settings against a runaway CPU.
//
//  Pocket version of the MiSTer core's g1_eeprom.sv (build 165): the save port
//  is the Pocket bridge's (data slot 1, rtl/pocket/pocket_nvram.sv), on the
//  bridge's own clock, 32 bits at a time. The memory is four true dual-port
//  M10K banks, one per byte lane of the bridge word: byte address 4n+k is in
//  bank k, word n. Port A is the 68000 (clk_sys), port B the bridge (nv_clk).
//  The bridge word holds the file's bytes big-endian, as the Pocket sends a
//  file: byte 4n in bits 31:24 ... byte 4n+3 in bits 7:0. The save file is
//  the EEPROM's 2,048 bytes in order, as MiSTer's .nvm.
//
//  The memory powers up as zero; `fill` writes $FF to all of it once (a blank
//  part, as MAME's nvram_default). The top level raises it when the PLL locks,
//  before the host loads the save slot (the fill takes 2,048 clocks, 36 us;
//  the host loads only after the SDRAM's 286 us power-up). Both games' records
//  use a correcting code that accepts all-$00 but rejects all-$FF.
//
//  Clock domains: clk_sys (port A, fill), nv_clk (port B)
//============================================================================

`default_nettype none

module g1_eeprom (
    input  wire         clk,
    input  wire         rst_n,

    // ---- 68000 side ----
    input  wire [10:0]  cpu_addr,     // byte address 0..2047
    input  wire [7:0]   cpu_din,      // D[7:0] only
    input  wire         cpu_sel,      // $FD8000-$FDFFFF decoded
    input  wire         cpu_wr,       // write strobe, one clock
    input  wire         cpu_unlock,   // write seen at $F88000-$F8FFFF
    output logic [7:0]  cpu_dout,

    // ---- Power-up fill ----
    input  wire         fill,         // level; the fill runs once after it rises

    // ---- Pocket bridge (save slot), nv_clk ----
    input  wire         nv_clk,
    input  wire [8:0]   nv_addr,      // 32-bit word address
    input  wire         nv_we,
    input  wire [31:0]  nv_din,
    output wire [31:0]  nv_dout,

    output logic        nv_dirty      // one-clock pulse per accepted CPU write
);

    //------------------------------------------------------------------------
    // Unlock: set by any write to $F88000-$F8FFFF, cleared by the next
    // accepted EEPROM write (a read does not consume it).
    //------------------------------------------------------------------------
    logic unlocked;

    wire write_accepted = cpu_sel && cpu_wr && unlocked;

    always_ff @(posedge clk) begin
        nv_dirty <= 1'b0;

        if (!rst_n) begin
            unlocked <= 1'b0;
        end else begin
            if (cpu_unlock) unlocked <= 1'b1;

            if (write_accepted) begin
                unlocked <= 1'b0;        // lock_after_write(true)
                nv_dirty <= 1'b1;
            end
        end
    end

    //------------------------------------------------------------------------
    // Fill with $FF, once
    //------------------------------------------------------------------------
    logic        filling = 1'b0;
    logic        filled  = 1'b0;
    logic [10:0] fill_a  = 11'd0;

    always_ff @(posedge clk) begin
        if (!filled && !filling && fill) filling <= 1'b1;
        if (filling) begin
            fill_a <= fill_a + 11'd1;
            if (fill_a == 11'd2047) begin
                filling <= 1'b0;
                filled  <= 1'b1;
            end
        end
    end

    //------------------------------------------------------------------------
    // The four banks
    //------------------------------------------------------------------------
    wire [10:0] a_addr = filling ? fill_a : cpu_addr;
    wire  [7:0] a_data = filling ? 8'hFF  : cpu_din;
    wire        a_we   = filling | write_accepted;

    logic [1:0] lane_q;                 // the lane of the address in the RAMs
    always_ff @(posedge clk) lane_q <= cpu_addr[1:0];

    wire [7:0] q_a [4];

    genvar k;
    generate for (k = 0; k < 4; k++) begin : bank
        altsyncram #(
            .operation_mode                     ("BIDIR_DUAL_PORT"),
            .intended_device_family             ("Cyclone V"),
            .lpm_type                           ("altsyncram"),
            .ram_block_type                     ("M10K"),
            .width_a                            (8),
            .widthad_a                          (9),
            .numwords_a                         (512),
            .width_b                            (8),
            .widthad_b                          (9),
            .numwords_b                         (512),
            .width_byteena_a                    (1),
            .width_byteena_b                    (1),
            .address_reg_b                      ("CLOCK1"),
            .indata_reg_b                       ("CLOCK1"),
            .wrcontrol_wraddress_reg_b          ("CLOCK1"),
            .byteena_reg_b                      ("CLOCK1"),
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
            .read_during_write_mode_mixed_ports ("DONT_CARE"),
            .power_up_uninitialized             ("FALSE")
        ) mem (
            // port A: the 68000, and the fill
            .clock0     (clk),
            .address_a  (a_addr[10:2]),
            .data_a     (a_data),
            .byteena_a  (1'b1),
            .wren_a     (a_we && (a_addr[1:0] == 2'(k))),
            .q_a        (q_a[k]),

            // port B: the bridge; lane k is bits 31-8k .. 24-8k
            .clock1     (nv_clk),
            .address_b  (nv_addr),
            .data_b     (nv_din[31 - 8*k -: 8]),
            .byteena_b  (1'b1),
            .wren_b     (nv_we),
            .q_b        (nv_dout[31 - 8*k -: 8])
        );
    end endgenerate

    assign cpu_dout = q_a[lane_q];

`ifdef SIMULATION
    // synthesis translate_off
    // Occasional blocked writes are normal (self-test checks the lock); a long
    // run of them points at the unlock decode.
    int blocked;
    always_ff @(posedge clk) begin
        if (cpu_sel && cpu_wr && !unlocked) begin
            blocked <= blocked + 1;
            if (blocked == 64)
                $display("g1_eeprom: 64 writes blocked by the lock. "
                         "Check the $F88000-$F8FFFF unlock decode.");
        end
    end
    // synthesis translate_on
`endif

endmodule

`default_nettype wire
