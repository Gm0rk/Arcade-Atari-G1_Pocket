#!/usr/bin/env python3
"""
make_test_rom.py - the system simulation's ROM file (sim_pocket/sys)

    make_test_rom.py <test68k.bin> <game: hydra|pitfight> <out.rom> <expect.hex> <words.txt>

out.rom    the file a packer would make: "G1P1" header + the 0x390600-byte image:
           the 68000 test program at 0, a flag byte at 0x3F0 (1 = Pit Fighter:
           run the CHECKSUM test), pseudo-random words in the first 64 words of
           each of the RLE ROM's 16 chunks (0x080000 + 0x20000 n), a small 6502
           program for the JSA II at 0x384000 with its vectors, zero elsewhere.
expect.hex the 16 RLE chunk checksums (MAME: the sum of the chunk's words, mod
           65536), the 68000 copies them to $FFA000 after a CHECKSUM.
words.txt  the bridge writes the harness makes: "offset word" per line (hex),
           the file's first 0x9000 bytes in order (the header and the range the
           shortened self-test reads), then the other non-zero words. The core
           writes only what it is sent; the SDRAM model starts at zero, so the
           result is the same as sending every word, much faster. With a sixth
           argument "full", every word of the file, in order (run.sh: FULL=1).

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import struct
import sys

prog, game, out_rom, out_exp, out_words = sys.argv[1:6]
full = len(sys.argv) > 6 and sys.argv[6] == 'full'     # send every word of the file
IMG = 0x390600
img = bytearray(IMG)
p = open(prog, 'rb').read()
img[0:len(p)] = p
img[0x3F0] = 1 if game == 'pitfight' else 0

seed = 0x1234567
def rnd():
    global seed
    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
    return (seed >> 8) & 0xFFFF

sums = []
for c in range(16):
    base = 0x080000 + c * 0x20000
    for w in range(64):
        v = rnd()
        img[base + 2 * w] = v >> 8
        img[base + 2 * w + 1] = v & 0xFF
    s = 0
    for w in range(0x10000):
        s = (s + (img[base + 2 * w] << 8 | img[base + 2 * w + 1])) & 0xFFFF
    sums.append(s)

# JSA II 6502: $4000 SEI CLD LDX #$FF TXS; $4005 INC $0000; JMP $4005
# NMI $4010: LDA $2802 (the command), RTI; IRQ $4013: RTI
jsa = 0x380000
code = bytes([0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xEE, 0x00, 0x00, 0x4C, 0x05, 0x40])
img[jsa + 0x4000: jsa + 0x4000 + len(code)] = code
img[jsa + 0x4010: jsa + 0x4014] = bytes([0xAD, 0x02, 0x28, 0x40])
img[jsa + 0xFFFA: jsa + 0x10000] = bytes([0x10, 0x40, 0x00, 0x40, 0x13, 0x40])

cfg = {'pitfight': bytes.fromhex('01 72 03 28 27 02 06 05 20'),
       'hydra':    bytes.fromhex('00 74 07 00 FF 00 01 03 00')}[game]
hdr = struct.pack('>II', 0x47315031, IMG) + cfg
hdr = hdr.ljust(0x1000, b'\0')
rom = hdr + bytes(img)
open(out_rom, 'wb').write(rom)

with open(out_exp, 'w') as f:
    for s in sums:
        f.write('%04x\n' % s)
    for _ in range(16):
        f.write('0000\n')

with open(out_words, 'w') as f:
    n = 0
    for off in range(0, len(rom), 4):
        w = struct.unpack('>I', rom[off:off + 4])[0]
        if full or off < 0x9000 or w != 0:
            f.write('%x %x\n' % (off, w))
            n += 1
print('%s: %d bytes, %d bridge words to send; checksums %s' % (out_rom, len(rom), n, ' '.join('%04x' % s for s in sums[:4])))
