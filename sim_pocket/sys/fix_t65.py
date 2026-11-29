#!/usr/bin/env python3
"""fix_t65.py - tidy GHDL's Verilog of the T65 6502 for Verilator (simulation only):
a net named `break` (a SystemVerilog keyword) is renamed, and where GHDL declared a
signal twice and assigned it to itself (a signal with the same name as an instance
output), the second declaration and the self-assignment are dropped."""
import re, sys
p = sys.argv[1]
lines = open(p).read().split('\n')
out, seen, mod = [], set(), None
for l in lines:
    l = re.sub(r'\bbreak\b', 'break_q', l)
    m = re.match(r'\s*module\s+(\w+)', l)
    if m:
        mod, seen = m.group(1), set()
    m = re.match(r'\s*(wire|reg)\s*(\[[^\]]*\])?\s*(\w+)\s*;', l)
    if m:
        if m.group(3) in seen:
            continue
        seen.add(m.group(3))
    m = re.match(r'\s*assign\s+(\w+)\s*=\s*(\w+)\s*;', l)
    if m and m.group(1) == m.group(2):
        continue
    out.append(l)
open(p, 'w').write('\n'.join(out))
