#!/usr/bin/env python3
"""
check_video.py - check the timing of core_top.v's video output block (iverilog)

Lifts the video block out of src/fpga/core/core_top.v as it stands (from the
`reg [23:0] vo_rgb` line to the `assign video_hs` line), drives it with a
57.27 MHz clk_sys and a ce_pix every 8 clocks, as g1_pocket does, and counts
the edges of video_rgb_clock (rising and falling: the framework's DDIO
registers take the colour's two halves and the syncs on them) that come within
MARGIN ns of a change of the video outputs (colour, DE, HS, VS). The count
must be 0. video_rgb_clock_90 only clocks the DDIO that makes the scaler's
pixel clock pin; the scaler samples the pins, which change on
video_rgb_clock's edges, so the check there is that each of its edges is
midway (2 clk_sys clocks) between two of video_rgb_clock's.

    python3 sim_pocket/video_check/check_video.py [--pixel 8] [--margin 15]

Adapted from the T-Unit Pocket port's check. Needs iverilog. Exit status 1 if
any edge is too close.

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import argparse, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ap = argparse.ArgumentParser()
ap.add_argument('--top', default=os.path.join(ROOT, 'src/fpga/core/core_top.v'))
ap.add_argument('--pixel', type=int, default=8, help='clk_sys clocks per pixel')
ap.add_argument('--margin', type=float, default=15.0, help='ns')
a = ap.parse_args()

src = open(a.top).read()
m0 = re.search(r"^\s*reg\s+\[23:0\]\s+vo_rgb\b.*$", src, re.M)
m1 = re.search(r"^assign video_hs\s*=.*$", src, re.M)
if not m0 or not m1:
    sys.exit('video block not found (expected a "reg [23:0] vo_rgb" line and an "assign video_hs" line)')
blk = src[m0.start():m1.end()]

tb = f'''`timescale 1ns/1ps
module tb;
reg clk_sys = 0; always #8.730 clk_sys = ~clk_sys;
reg [7:0] ph = 0;
wire ce_pix = (ph == 0);
reg [23:0] vid_rgb = 0; reg vid_de = 0, vid_hs = 0, vid_vs = 0;
reg [9:0] dot = 0;
wire [23:0] video_rgb; wire video_rgb_clock, video_rgb_clock_90, video_de, video_skip, video_vs, video_hs;
always @(posedge clk_sys) ph <= (ph == {a.pixel - 1}) ? 0 : ph + 1;
// g1_pocket's outputs: registered on the pixel enable
always @(posedge clk_sys) if (ce_pix) begin
    dot <= (dot == 455) ? 0 : dot + 1;
    vid_rgb <= vid_rgb + 24'h010203;
    vid_de  <= (dot < 336);
    vid_hs  <= (dot >= 368 && dot < 404);
    vid_vs  <= (dot == 5);
end
{blk}
realtime t_chg = -100, t_clk = -100; integer bad = 0, bad90 = 0, n = 0, hi = 0;
always @(video_rgb or video_de or video_hs or video_vs) if ($realtime > 0) t_chg = $realtime;   // not the power-up values
always @(posedge video_rgb_clock) begin n = n + 1; t_clk = $realtime; if ($realtime - t_chg < {a.margin}) begin bad = bad + 1; if (bad < 3) $display("bad edge at %0t, change at %0t", $realtime, t_chg); end end
always @(negedge video_rgb_clock) begin t_clk = $realtime; if ($realtime - t_chg < {a.margin}) bad = bad + 1; end
always @(video_rgb_clock_90) if (t_clk > 0 && ($realtime - t_clk < 34.0 || $realtime - t_clk > 36.0)) bad90 = bad90 + 1;
always @(posedge clk_sys) if (video_rgb_clock) hi = hi + 1;
initial begin #200000; $display("pixels %0d, edges within {a.margin} ns of a data change: %0d (video_rgb_clock); video_rgb_clock_90 edges not midway: %0d; clock high %0.1f of {a.pixel} clocks", n, bad, bad90, hi * 1.0 / n); $finish; end
endmodule
'''
with tempfile.TemporaryDirectory() as d:
    open(os.path.join(d, 'tb.v'), 'w').write(tb)
    subprocess.run(['iverilog', '-o', os.path.join(d, 'tb'), os.path.join(d, 'tb.v')], check=True)
    out = subprocess.run(['vvp', os.path.join(d, 'tb')], capture_output=True, text=True).stdout
print('\n'.join(l for l in out.splitlines() if l.startswith('bad')))
line = [l for l in out.splitlines() if l.startswith('pixels')][0]
print(line)
sys.exit(0 if ' change: 0 (video_rgb_clock); video_rgb_clock_90 edges not midway: 0;' in line else 1)
