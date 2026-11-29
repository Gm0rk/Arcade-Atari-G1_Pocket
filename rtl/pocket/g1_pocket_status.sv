//============================================================================
//  Atari G1 for the Analogue Pocket
//  g1_pocket_status.sv -- Status Boxes: a panel of 5 x 16 boxes
//
//  Drawn at the top left of the picture (or of the black frames sent while
//  the board is held in reset): green = 1, dark red = 0, box 0 on the left,
//  each row's 16 bits taken once a frame. Boxes are 12 x 12 pixels on a
//  16-pixel pitch from (8, 8), on a black backdrop. What each box means is in
//  docs/POCKET_PORT.md ("Status Boxes").
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//  Clock domain: clk_sys
//============================================================================

`default_nettype none

module g1_pocket_status (
    input  wire         clk,
    input  wire         frame,         // one clock at the start of a frame
    input  wire  [8:0]  x,             // visible column 0..335
    input  wire  [7:0]  y,             // visible line 0..239
    input  wire [15:0]  row0, row1, row2, row3, row4,
    output logic        on,            // this pixel belongs to the panel
    output logic [23:0] rgb
);

    logic [15:0] r [5];
    always_ff @(posedge clk)
        if (frame) begin
            r[0] <= row0; r[1] <= row1; r[2] <= row2; r[3] <= row3; r[4] <= row4;
        end

    localparam int X0 = 8, Y0 = 8;

    wire [9:0] xo = {1'b0, x} - 10'(X0);
    wire [8:0] yo = {1'b0, y} - 9'(Y0);

    // backdrop: 4 pixels round the boxes
    wire back = (x >= 9'(X0 - 4)) && (x < 9'(X0 + 16*16)) &&
                (y >= 8'(Y0 - 4)) && (y < 8'(Y0 + 5*16));
    wire in_x = !xo[9] && (xo[9:4] < 6'd16) && (xo[3:0] < 4'd12);
    wire in_y = !yo[8] && (yo[8:4] < 5'd5)  && (yo[3:0] < 4'd12);

    wire [3:0] col = xo[7:4];
    wire [2:0] row = yo[6:4];
    wire       bit_on = r[row][col];

    always_comb begin
        on  = back;
        rgb = 24'h000000;
        if (in_x && in_y) rgb = bit_on ? 24'h00C800 : 24'h600000;
    end

endmodule

`default_nettype wire
