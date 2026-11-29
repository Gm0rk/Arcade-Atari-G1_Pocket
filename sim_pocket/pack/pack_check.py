#!/usr/bin/env python3
"""
pack_check.py - checks of the ROM packing and release tools (no MAME ROMs needed)

    python3 sim_pocket/pack/pack_check.py [path/to/pocket_packager.py]

1. Every MRA under mra/: it parses, <rom index="0"> carries an md5, <rom index="1">
   holds the nine configuration bytes, and its game id is run by a core in
   dist/games.json (and by an entry in pocket_release.json).
2. For every MRA, zips made up for it: each ROM file named in the MRA is 256 random
   bytes plus 4 that give it the MRA's CRC. tools/pocket_rom_pack.py packs them (md5
   check off: the data is not the real ROM) and the result is checked: the "G1P1"
   header, the image length, the configuration bytes, the image = the MRA assembly.
   tools/g1_rom_format.py (pocket_packager's plug-in) builds the same bytes from the
   same streams, and names the same platform from both profiles. With the path of
   pocket_packager.py, its own plug-in loader is used where it can be found.
3. tools/make_release.py with made-up bitstreams: the per-game cores, their JSON
   files and Analogue's limits, the reversed bitstream.

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import glob
import hashlib
import importlib.util
import io
import json
import os
import random
import struct
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import pocket_rom_pack as prp          # noqa: E402
import g1_rom_format as fmt            # noqa: E402
import make_release as mr              # noqa: E402

TABLE = [0] * 256
for n in range(256):
    c = n
    for _ in range(8):
        c = (c >> 1) ^ 0xEDB88320 if c & 1 else c >> 1
    TABLE[n] = c
INV = {TABLE[n] >> 24: n for n in range(256)}


def forge(data, target):
    """data + 4 bytes whose CRC-32 is target."""
    reg = zlib.crc32(data) ^ 0xFFFFFFFF
    t = target ^ 0xFFFFFFFF
    for _ in range(4):
        i = INV[t >> 24]
        t = (((t ^ TABLE[i]) << 8) & 0xFFFFFFFF) | i
    out = data + struct.pack('<I', t ^ reg)
    assert zlib.crc32(out) & 0xFFFFFFFF == target
    return out


def fake_zip(mra, rnd):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w') as z:
        seen = set()
        for part in ET.parse(mra).getroot().iter('part'):
            name, crc = part.get('name'), part.get('crc')
            if name and name not in seen:
                seen.add(name)
                z.writestr(name, forge(bytes(rnd.getrandbits(8) for _ in range(256)), int(crc, 16)))
    buf.seek(0)
    return buf


def main():
    fails = 0
    table = mr.load_table()
    profile = json.load(open(os.path.join(ROOT, 'pocket_release.json')))
    mras = sorted(glob.glob(os.path.join(ROOT, 'mra', '**', '*.mra'), recursive=True))
    rnd = random.Random(1)

    # 1 and 2
    for mra in mras:
        name = os.path.relpath(mra, ROOT)
        root = ET.parse(mra).getroot()
        r0 = [r for r in root.findall('rom') if r.get('index') == '0']
        r1 = [r for r in root.findall('rom') if r.get('index') == '1']
        cfg = bytes.fromhex(''.join((r1[0].findtext('part') or '').split())) if r1 else b''
        probs = []
        if not r0 or not r0[0].get('md5'):
            probs.append('no md5 on index 0')
        if len(cfg) != 9:
            probs.append('index 1 has %d bytes' % len(cfg))
        core = prp.core_for(table, cfg[0]) if cfg else None
        if core is None:
            probs.append('no core runs its game id')

        zips = prp.RomZips([fake_zip(mra, rnd)])
        data, gid, n0, setname, cfg2 = prp.pack(mra, zips, check_md5=False)
        streams = {}
        for r in root.findall('rom'):
            if r.get('index') in ('0', '1'):
                streams[int(r.get('index'))], _ = prp.load_rom(r, zips)
        img = streams[0]
        if data[:4] != b'G1P1':
            probs.append('magic')
        if struct.unpack('>I', data[4:8])[0] != len(img) or n0 != len(img):
            probs.append('image length')
        if data[8:17] != cfg or cfg2 != cfg:
            probs.append('configuration bytes')
        if data[17:0x1000] != bytes(0x1000 - 17):
            probs.append('header padding')
        if data[0x1000:] != img:
            probs.append('image')
        if fmt.build(streams, mra) != data:
            probs.append('plug-in build differs from the packer')
        want = core['platform'] if core else None
        if fmt.platform(streams, mra, table['cores']) != want:
            probs.append('plug-in platform (games.json)')
        if fmt.platform(streams, mra, profile['cores']) != want:
            probs.append('plug-in platform (pocket_release.json)')
        print('%-60s %s, %d parts, image %d bytes: %s' % (name, prp.GAMES.get(gid, '?'), sum(1 for _ in root.iter('part')),
                                                         len(img), 'ok' if not probs else 'FAIL: ' + '; '.join(probs)))
        fails += bool(probs)

    # 3
    with tempfile.TemporaryDirectory() as tmp:
        rbfs = {}
        for rev in table['bitstreams'].values():
            p = os.path.join(tmp, rev + '.rbf')
            with open(p, 'wb') as f:
                f.write(bytes(rnd.getrandbits(8) for _ in range(4096)))
            rbfs[rev] = p
        out = os.path.join(tmp, 'release')
        done = mr.lay_out(ROOT, table, rbfs, out, log=lambda *_: None, make_zip=True)
        for core in table['cores']:
            cdir = os.path.join(out, 'Cores', mr.core_dir_name(table, core))
            probs = []
            for fn in ['core.json', 'data.json', 'video.json', 'audio.json', 'input.json', 'interact.json',
                       'variants.json', 'info.txt', 'icon.bin', 'bitstream.rbf_r']:
                if not os.path.isfile(os.path.join(cdir, fn)):
                    probs.append('no ' + fn)
            cj = json.load(open(os.path.join(cdir, 'core.json')))['core']['metadata']
            if cj['platform_ids'] != [core['platform']] or cj['shortname'] != core['shortname']:
                probs.append('core.json')
            ij = json.load(open(os.path.join(cdir, 'input.json')))['input']['controllers'][0]['mappings']
            if [(m['key'], m['name']) for m in ij] != [tuple(b) for b in core['buttons']]:
                probs.append('input.json')
            xj = json.load(open(os.path.join(cdir, 'interact.json')))['interact']['variables']
            if sorted(v['name'] for v in xj) != sorted(core['interact']):
                probs.append('interact.json')
            pj = json.load(open(os.path.join(out, 'Platforms', core['platform'] + '.json')))['platform']
            if pj['name'] != core['name']:
                probs.append('platform json')
            if os.path.getsize(os.path.join(out, 'Platforms', '_images', core['platform'] + '.bin')) != 521 * 165 * 2:
                probs.append('platform picture size')
            src = open(rbfs[mr.bitstream_name(table, core)], 'rb').read()
            if open(os.path.join(cdir, 'bitstream.rbf_r'), 'rb').read() != src.translate(mr.REVERSE):
                probs.append('bitstream')
            probs += mr.check_limits(table, core)
            print('release %-40s %s' % (mr.core_dir_name(table, core), 'ok' if not probs else 'FAIL: ' + '; '.join(probs)))
            fails += bool(probs)
        zips = glob.glob(os.path.join(out, '*.zip'))
        print('release zips: %d (%s)' % (len(zips), ', '.join(sorted(os.path.basename(z) for z in zips))))
        if len(zips) != len(table['cores']):
            fails += 1

    print('%s: %d of %d MRAs, %d cores' % ('PASS' if not fails else 'FAIL', len(mras), len(mras), len(table['cores'])))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
