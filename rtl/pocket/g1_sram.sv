//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_sram.sv -- work RAM $FF8000-$FFFFFF in the Pocket's SRAM
//
//  The upper half of the G1's 64 KB work RAM (16 K words: the 68000's stack
//  and variables; the video side never reads it) lives in the Pocket's
//  asynchronous SRAM (AS6C2016-55, 128 K x 16, 55 ns), which saves 32 of the
//  FPGA's 308 M10K. Only the 68000 uses it, through g1_top's xram_* port.
//
//  Reads: the address and OE go out on the edge the request is seen, the pins
//  are taken into the input registers 5 clocks later (87 ns), and the word is
//  in dout with `have` a clock after that: 7 clocks from the start of the bus
//  cycle, where the board's RAM wait states put DTACK at 8 or more. `have`
//  holds until AS rises; a read whose cycle ended before its word came (a
//  watchdog reset) does not raise it.
//
//  Writes: the strobe is taken into a one-word buffer at once (the 68000's
//  DTACK does not wait for it), then written in 5 clocks: address, UB/LB and
//  data out on the first edge, WE low for the next 3 (52 ns, tWP 45 ns), WE
//  high on the fifth with address and data held (tWR and tDH are 0). A read
//  waits for a buffered write, and one idle clock separates a write from a
//  following read (the data bus turns around).
//
//  At power-up the 16 K words are cleared once (1.4 ms), as the MiSTer's block
//  RAM starts at 0; clear_done reports it. Nothing else resets the RAM: like
//  the board's, it keeps its contents through the game's resets.
//
//  The pin registers are meant for the I/O cells (FAST_*_REGISTER in the
//  .qsf), so the strobes' timing does not depend on placement.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//  Clock domain: clk_sys (57.27 MHz, 17.46 ns)
//============================================================================

`default_nettype none

module g1_sram (
    input  wire         clk,
    input  wire         reset,        // PLL not locked: holds the controller (not the RAM)

    output logic        clear_done,

    // ---- 68000 side (g1_top xram_*) ----
    input  wire  [13:0] addr,
    input  wire  [15:0] din,
    input  wire   [1:0] be,           // {UDS, LDS}
    input  wire         rd,           // one clock: a read cycle has started
    input  wire         wr,           // one clock: a write strobe
    input  wire         as_n,         // the 68000's AS
    output logic [15:0] dout,
    output logic        have,

    // ---- SRAM pins ----
    output logic [16:0] sram_a,
`ifdef SRAM_SIM
    input  wire  [15:0] sram_dq_i,
    output logic [15:0] sram_dq_o,
    output logic        sram_dq_oe,
`else
    inout  wire  [15:0] sram_dq,
`endif
    output logic        sram_oe_n,
    output logic        sram_we_n,
    output logic        sram_ub_n,
    output logic        sram_lb_n
);

    //------------------------------------------------------------------------
    // Pins
    //------------------------------------------------------------------------
    // The pins power up idle (no write strobe before the first reset clock).
    logic [15:0] dq_out = 16'd0;
    logic        dq_oe  = 1'b0;
    logic [15:0] dq_in;
    initial begin
        sram_a = 17'd0; sram_oe_n = 1'b1; sram_we_n = 1'b1; sram_ub_n = 1'b1; sram_lb_n = 1'b1;
    end

`ifdef SRAM_SIM
    assign sram_dq_o  = dq_out;
    assign sram_dq_oe = dq_oe;
    always_ff @(posedge clk) dq_in <= sram_dq_i;
`else
    assign sram_dq = dq_oe ? dq_out : 16'hZZZZ;
    always_ff @(posedge clk) dq_in <= sram_dq;
`endif

    //------------------------------------------------------------------------
    // Requests
    //------------------------------------------------------------------------
    logic        wb_v;                 // a write is buffered
    logic [13:0] wb_a;
    logic [15:0] wb_d;
    logic  [1:0] wb_be;

    logic        rq_v;                 // a read is waiting
    logic [13:0] rq_a;
    logic        rd_live;              // the read belongs to the bus cycle in progress

    typedef enum logic [2:0] { S_IDLE, S_WRITE, S_TURN, S_READ, S_CLEAR } state_t;
    state_t      st;
    logic  [2:0] step;
    logic [14:0] clr_a;                // 0..16383, bit 14 = done

    assign clear_done = clr_a[14];

    // (a plain always: the pins' power-up values come from the initial block above)
    always @(posedge clk) begin
        if (reset) begin
            st         <= S_CLEAR;
            step       <= 3'd0;
            clr_a      <= 15'd0;
            wb_v       <= 1'b0;
            rq_v       <= 1'b0;
            rd_live    <= 1'b0;
            have       <= 1'b0;
            dq_oe      <= 1'b0;
            sram_oe_n  <= 1'b1;
            sram_we_n  <= 1'b1;
            sram_ub_n  <= 1'b1;
            sram_lb_n  <= 1'b1;
            sram_a     <= 17'd0;
        end
        else begin
            // ---- requests from the 68000 ----
            if (wr) begin
                wb_v  <= 1'b1;
                wb_a  <= addr;
                wb_d  <= din;
                wb_be <= be;
            end
            if (rd) begin
                rq_v    <= 1'b1;
                rq_a    <= addr;
                rd_live <= 1'b1;
                have    <= 1'b0;
            end
            else if (as_n) begin
                rd_live <= 1'b0;
                have    <= 1'b0;
            end

            // ---- sequencer ----
            case (st)
            S_CLEAR: begin
                // the same five steps as a write, data 0, both bytes
                case (step)
                3'd0: begin
                    sram_a    <= {3'd0, clr_a[13:0]};
                    dq_out    <= 16'd0;
                    dq_oe     <= 1'b1;
                    sram_ub_n <= 1'b0;
                    sram_lb_n <= 1'b0;
                    sram_oe_n <= 1'b1;
                    sram_we_n <= 1'b1;
                    step      <= 3'd1;
                end
                3'd1, 3'd2, 3'd3: begin
                    sram_we_n <= 1'b0;
                    step      <= step + 3'd1;
                end
                default: begin
                    sram_we_n <= 1'b1;
                    step      <= 3'd0;
                    clr_a     <= clr_a + 15'd1;
                    if (clr_a[13:0] == 14'h3FFF) st <= S_TURN;
                end
                endcase
            end

            S_IDLE: begin
                if (wb_v || wr) begin
                    // a write (also the one arriving this clock)
                    sram_a    <= {3'd0, wr ? addr : wb_a};
                    dq_out    <= wr ? din : wb_d;
                    dq_oe     <= 1'b1;
                    sram_ub_n <= !(wr ? be[1] : wb_be[1]);
                    sram_lb_n <= !(wr ? be[0] : wb_be[0]);
                    sram_oe_n <= 1'b1;
                    sram_we_n <= 1'b1;
                    wb_v      <= 1'b0;
                    st        <= S_WRITE;
                    step      <= 3'd1;
                end
                else if (rq_v || rd) begin
                    sram_a    <= {3'd0, rd ? addr : rq_a};
                    dq_oe     <= 1'b0;
                    sram_ub_n <= 1'b0;
                    sram_lb_n <= 1'b0;
                    sram_oe_n <= 1'b0;
                    sram_we_n <= 1'b1;
                    rq_v      <= 1'b0;
                    st        <= S_READ;
                    step      <= 3'd1;
                end
                else begin
                    dq_oe     <= 1'b0;
                    sram_oe_n <= 1'b1;
                    sram_we_n <= 1'b1;
                end
            end

            S_WRITE: begin
                // step 1-3: WE low; step 4: WE high, address and data held
                if (step == 3'd4) begin
                    sram_we_n <= 1'b1;
                    st        <= S_TURN;
                end
                else begin
                    sram_we_n <= 1'b0;
                    step      <= step + 3'd1;
                end
            end

            S_TURN: begin
                // the data bus released for a clock before anything else
                dq_oe     <= 1'b0;
                sram_we_n <= 1'b1;
                sram_oe_n <= 1'b1;
                st        <= S_IDLE;
            end

            S_READ: begin
                // the pins are in dq_in at step 5's edge (5 clocks after the address went out)
                if (step == 3'd6) begin
                    dout      <= dq_in;
                    if (rd_live && !rd && !as_n) have <= 1'b1;
                    sram_oe_n <= 1'b1;
                    st        <= S_IDLE;
                end
                else step <= step + 3'd1;
            end

            default: st <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
