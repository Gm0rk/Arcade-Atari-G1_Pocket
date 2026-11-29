// sim_main.cpp - system simulation harness (Verilator) for sim_pocket/sys/tb_sys.sv
//
// Plays the Pocket: the clocks (clk_74a 74.25 MHz; clk_sys 57.27 MHz and clk_ram
// 114.55 MHz, phase aligned, as the PLL makes them), the host's bridge writes of
// the ROM file (words.txt from make_test_rom.py, one write every --gap clk_74a
// clocks) and of the save slot, "slots complete", the release of the core; then
// Core Settings writes (Status Boxes, Reset) and a read-back of the save slot
// through the bridge. Frames the core sends are written as PPM files on request.
//
//   obj_dir/Vtb_sys [--gap N] [--frames N] [--dump a,b,...] [--reset] [--max-ms N]
//
// Exit status 0 when every check passes.
//
// Copyright (C) 2026 Gm0rk - GPL-3.0-or-later

#include "Vtb_sys.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <set>

static Vtb_sys *top;
static uint64_t t_ps = 0;

// ---- options ----
static int    opt_gap = 28;          // clk_74a clocks between bridge writes (10.6 MB/s)
static int    opt_frames = 3;        // frames to run after the test program has finished
static double opt_max_ms = 400.0;
static bool   opt_reset = true;      // exercise Core Settings > Reset
static bool   opt_refused = false;   // the ROM is the other game's: the board must stay in reset
static bool   ever_ran = false;
static std::set<int> opt_dump;       // frame numbers to write as PPM

// ---- video capture ----
static std::vector<uint8_t> frame(336 * 240 * 3);
static int vx = 0, vy = 0, frame_no = 0, frame_lines = 0;
static bool de_d = false, vs_d = false;
static int  bad_lines = 0;

static void save_ppm(int n)
{
    char name[64];
    snprintf(name, sizeof name, "frame_%03d.ppm", n);
    FILE *f = fopen(name, "wb");
    if (!f) return;
    fprintf(f, "P6\n336 240\n255\n");
    fwrite(frame.data(), 1, frame.size(), f);
    fclose(f);
    printf("[%8.3f ms] wrote %s\n", t_ps / 1e9, name);
}

static void video_sample()
{
    // on a clk_sys rising edge, before it: the core's registered outputs
    if (!top->ce_pix) return;
    bool de = top->vid_de, vs = top->vid_vs;
    if (de) {
        if (vx < 336 && vy < 240) {
            uint32_t c = top->vid_rgb;
            uint8_t *p = &frame[(vy * 336 + vx) * 3];
            p[0] = c >> 16; p[1] = c >> 8; p[2] = c;
        }
        vx++;
    }
    if (de_d && !de) {
        if (vx != 336) {
            if (bad_lines < 6) printf("[%8.3f ms] frame %d line %d: %d pixels\n", t_ps / 1e9, frame_no, vy, vx);
            bad_lines++;
        }
        vx = 0; vy++; frame_lines++;
    }
    if (vs && !vs_d) {
        if (frame_lines != 0 && frame_lines != 240) {
            printf("[%8.3f ms] frame %d: %d lines\n", t_ps / 1e9, frame_no, frame_lines);
            bad_lines++;
        }
        if (opt_dump.count(frame_no)) save_ppm(frame_no);
        frame_no++;
        vy = 0; frame_lines = 0;
    }
    de_d = de; vs_d = vs;
}

// ---- the host ----
struct W { uint32_t off, data; };
static std::vector<W> rom_words;
enum { H_WAIT_SDRAM, H_ROM, H_SAVE, H_DONE, H_RUN, H_STATUS, H_WAIT_END, H_RESET, H_RESET_WAIT, H_READBACK, H_CHECK, H_END };
static int    hs = H_WAIT_SDRAM;
static size_t hi = 0;
static int    hgap = 0, hwait = 0;
static uint8_t save_in[2048], save_out[2048];
static int    rb_phase = 0;
static int    frames_at_done = -1;
static uint64_t t_done_ps = 0;
static int    reset_seen_low = 0, reset_saw_start = 0;
static int    fails = 0;

static uint32_t save_word(int w)
{
    return (uint32_t)save_in[4 * w] << 24 | (uint32_t)save_in[4 * w + 1] << 16 |
           (uint32_t)save_in[4 * w + 2] << 8 | save_in[4 * w + 3];
}

static void bridge_write(uint32_t a, uint32_t d)
{
    top->bridge_wr = 1; top->bridge_addr = a; top->bridge_wr_data = d;
}

// called just after a clk_74a rising edge: sets the inputs for the next one
static void host_step()
{
    top->bridge_wr = 0;
    top->bridge_rd = 0;
    switch (hs) {
    case H_WAIT_SDRAM:
        if (top->sdram_ready) {
            printf("[%8.3f ms] SDRAM ready; sending the ROM file (%zu words, a write every %d clocks)\n",
                   t_ps / 1e9, rom_words.size(), opt_gap);
            hs = H_ROM; hi = 0; hgap = 0;
        }
        break;
    case H_ROM:
        if (hgap > 0) { hgap--; break; }
        bridge_write(0x10000000u + rom_words[hi].off, rom_words[hi].data);
        hgap = opt_gap - 1;
        if (++hi == rom_words.size()) { hs = H_SAVE; hi = 0; }
        break;
    case H_SAVE:
        if (hgap > 0) { hgap--; break; }
        bridge_write(0x20000000u + 4 * hi, save_word(hi));
        hgap = opt_gap - 1;
        if (++hi == 512) {
            hs = H_DONE; hwait = 200;
            printf("[%8.3f ms] ROM and save sent; slots complete\n", t_ps / 1e9);
        }
        break;
    case H_DONE:
        top->slots_complete = 1;
        if (--hwait == 0) {
            top->run_req = 1;
            hs = H_RUN;
            printf("[%8.3f ms] core released (reset_n high)\n", t_ps / 1e9);
        }
        break;
    case H_RUN:
        if (top->board_run) ever_ran = true;
        if (opt_refused) {
            if (frames_at_done < 0) { frames_at_done = frame_no; }
            if (frame_no >= frames_at_done + 3) {
                printf("[%8.3f ms] %s\n", t_ps / 1e9, ever_ran ? "the board ran: the other game's ROM was NOT refused"
                                                            : "the board stayed in reset 3 frames after the release: the other game's ROM was refused");
                if (ever_ran) fails++;
                opt_dump.insert(frame_no + 1);
                frames_at_done = frame_no; hs = H_STATUS;
            }
            break;
        }
        if (top->result_word == 0x600D && frames_at_done < 0) {
            frames_at_done = frame_no; t_done_ps = t_ps;
            printf("[%8.3f ms] 68000 test program: all passed ($600D)\n", t_ps / 1e9);
        }
        if ((top->result_word & 0xFFF0) == 0xBAD0 || top->result_word == 0xDEAD) {
            printf("[%8.3f ms] 68000 test program: FAILED, result $%04X\n", t_ps / 1e9, top->result_word);
            fails++; hs = H_READBACK; hi = 0; rb_phase = 0;
            break;
        }
        if (frames_at_done >= 0 && frame_no >= frames_at_done + opt_frames) {
            hs = H_STATUS; hwait = 0;
        }
        break;
    case H_STATUS:
        // Core Settings > Status Boxes on; one frame is dumped (with the panel
        // in a debug build, STATUS=1; production builds have none)
        bridge_write(0x40000014u, 1);
        opt_dump.insert(frame_no + 1);
        frames_at_done = frame_no;
        hs = opt_refused ? H_WAIT_END : opt_reset ? H_RESET : H_READBACK; hi = 0; rb_phase = 0;
        break;
    case H_WAIT_END:
        if (frame_no >= frames_at_done + 2) hs = H_END + 1;
        break;
    case H_RESET:
        if (frame_no < frames_at_done + 2) break;
        printf("[%8.3f ms] Core Settings > Reset\n", t_ps / 1e9);
        bridge_write(0x4000000Cu, 1);
        reset_seen_low = 0; reset_saw_start = 0;
        hs = H_RESET_WAIT;
        break;
    case H_RESET_WAIT:
        if (!top->board_run) reset_seen_low = 1;
        if (reset_seen_low && top->board_run && top->result_word == 0x1111) reset_saw_start = 1;
        if (reset_saw_start && top->result_word == 0x600D && top->loop_count > 0) {
            printf("[%8.3f ms] the game restarted after Reset and passed again (loop count %u)\n", t_ps / 1e9, top->loop_count);
            hs = H_READBACK; hi = 0; rb_phase = 0;
        }
        break;
    case H_READBACK:
        // bridge reads are buffered: the address, 3 clocks, the read strobe, the data a clock later
        top->bridge_addr = 0x20000000u + 4 * hi;
        if (rb_phase == 3) top->bridge_rd = 1;
        if (rb_phase == 4) {
            uint32_t d = top->bridge_rd_data;
            for (int k = 0; k < 4; k++) save_out[4 * hi + k] = d >> (24 - 8 * k);
            rb_phase = -1;
            if (++hi == 512) {
                int bad = 0;
                for (int k = 0; k < 2048; k++) {
                    uint8_t want = (k == 0) ? 0x5A : (k == 1) ? 0xC3 : save_in[k];
                    if (save_out[k] != want) {
                        if (bad < 5) printf("save byte %d: %02X, want %02X\n", k, save_out[k], want);
                        bad++;
                    }
                }
                printf("[%8.3f ms] save slot read back through the bridge: %s (2048 bytes; bytes 0-1 written by the game, the rest as loaded)\n",
                       t_ps / 1e9, bad ? "MISMATCH" : "as expected");
                if (bad) fails++;
                hs = H_CHECK;
            }
        }
        rb_phase++;
        break;
    case H_CHECK:
        top->check = 1;
        hs = H_END;
        break;
    default:
        break;
    }
}

static void load_words(const char *name)
{
    FILE *f = fopen(name, "r");
    if (!f) { perror(name); exit(2); }
    unsigned o, d;
    while (fscanf(f, "%x %x", &o, &d) == 2) rom_words.push_back({o, d});
    fclose(f);
}

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--gap") && i + 1 < argc) opt_gap = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--frames") && i + 1 < argc) opt_frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--max-ms") && i + 1 < argc) opt_max_ms = atof(argv[++i]);
        else if (!strcmp(argv[i], "--no-reset")) opt_reset = false;
        else if (!strcmp(argv[i], "--expect-refused")) opt_refused = true;
        else if (!strcmp(argv[i], "--dump") && i + 1 < argc) {
            char *s = argv[++i];
            for (char *t = strtok(s, ","); t; t = strtok(nullptr, ",")) opt_dump.insert(atoi(t));
        }
    }
    load_words("words.txt");
    for (int k = 0; k < 2048; k++) save_in[k] = (uint8_t)(k * 7 + 0x11);
    save_in[2] = 0x77;

    top = new Vtb_sys;
    top->clk_74a = 0; top->clk_sys = 0; top->clk_ram = 0;
    top->pll_locked = 0;
    top->cont1_key = 0x30000010;     // a docked pad with analog sticks (type 3), A held
    top->eval();

    // edges in ps: clk_ram every 4365 ps (114.55 MHz), clk_sys on every other
    // clk_ram edge, rising with it; clk_74a every 6734 ps (74.25 MHz)
    const uint64_t HR = 4365, H74 = 6734;
    uint64_t t_ram = HR, t_74 = H74;
    uint64_t ram_edges = 0;
    const uint64_t t_max = (uint64_t)(opt_max_ms * 1e9);

    while (!Verilated::gotFinish() && t_ps < t_max && hs != H_END + 1) {
        bool do_ram = (t_ram <= t_74);
        t_ps = do_ram ? t_ram : t_74;
        if (t_ps > 2000000) top->pll_locked = 1;     // the PLL locks after 2 us
        if (do_ram) {
            ram_edges++;
            // clk_sys's edges come with clk_ram's rising edges, alternately
            // rising and falling: the two rise together, as from the PLL
            if (!top->clk_ram) {
                if (!top->clk_sys) video_sample();
                top->clk_sys = !top->clk_sys;
            }
            top->clk_ram = !top->clk_ram;
            top->eval();
            t_ram += HR;
        } else {
            bool rise = !top->clk_74a;
            top->clk_74a = !top->clk_74a;
            top->eval();
            if (rise) {
                if (hs == H_END) {
                    if (top->check_done) hs = H_END + 1;
                } else host_step();
                top->eval();
            }
            t_74 += H74;
        }
    }
    top->final();

    printf("frames received %d, lines with a wrong width or frames with a wrong height %d\n", frame_no, bad_lines);
    if (bad_lines) fails++;
    if (hs != H_END + 1) { printf("did not finish (host state %d) by %.1f ms\n", hs, t_ps / 1e9); fails++; }
    if (!opt_refused && !top->check_pass) fails++;
    printf("%s\n", fails ? "SYSTEM TEST: FAIL" : "SYSTEM TEST: PASS");
    delete top;
    return fails ? 1 : 0;
}
