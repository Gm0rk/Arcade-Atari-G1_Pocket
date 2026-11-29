#!/usr/bin/env python3
"""
pocket_rom_pack.py - build the Pocket's ROM file for one Atari G1 game from its MRA and the MAME zip

The Pocket has no MRA loader. This script does what Main_MiSTer does with an MRA
(the interleave / map rules of its ROM assembly) and writes one file for data slot 0
(see rtl/pocket/g1_pocket_dl.sv), all words 32-bit big-endian:

    0x0000  header, 4 KB: "G1P1" (0x47315031), the image length, then the MRA's
            nine configuration bytes (<rom index="1">) from bit 31 of word 2; zeros
    0x1000  the image (<rom index="0">), 0x390600 bytes for every set

The first configuration byte is the game id (0 Hydra, 1 Pit Fighter). It decides the
Pocket core that runs the file (dist/games.json): each game has its own bitstream, and a
core refuses the other game's file.

Usage:
    pocket_rom_pack.py --mra "mra/Pit Fighter (rev 9).mra" --zips /path/to/mame/roms -o pitfight.rom
    pocket_rom_pack.py --mra <mra> --zips <zips> --release release
        (writes release/Assets/<the game's platform>/common/<setname>.rom)
    pocket_rom_pack.py --all mra --zips <zips> --release release
        (every MRA under the folder, _alternatives included)

Every <rom> element's md5 attribute is checked against the data that went into it
(Main_MiSTer's check), so a wrong or incomplete zip is reported. Use merged sets
(pitfight.zip, hydra.zip), as on the MiSTer.

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""

import argparse
import glob
import hashlib
import json
import os
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile
import zlib

HDR_BYTES = 0x1000
MAGIC = 0x47315031          # "G1P1"
IMAGE_BYTES = 0x390600
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAMES = {0: 'Hydra', 1: 'Pit Fighter'}


class RomZips:
    """Finds ROM files by CRC (then by name) in a list of zip files."""

    def __init__(self, paths):
        self.by_crc, self.by_name = {}, {}
        for p in paths:
            z = zipfile.ZipFile(p)
            for info in z.infolist():
                self.by_crc.setdefault('%08x' % info.CRC, (z, info))
                self.by_name.setdefault(info.filename.split('/')[-1].lower(), (z, info))

    def read(self, name, crc):
        hit = self.by_crc.get(crc.lower() if crc else None) or self.by_name.get((name or '').lower())
        if hit is None:
            raise FileNotFoundError('%s (crc %s) is not in the zips' % (name, crc))
        z, info = hit
        data = z.read(info)
        if crc and '%08x' % (zlib.crc32(data) & 0xffffffff) != crc.lower():
            raise ValueError('%s: CRC mismatch' % name)
        return data


class Loader:
    """Main_MiSTer's ROM assembly for one <rom> element (interleave / map)."""

    def __init__(self):
        self.data = bytearray()
        self.romlen = [0] * 8
        self.unitlen = 1
        self.md5 = hashlib.md5()

    def rom_data(self, buf, mp):
        self.md5.update(buf)
        if not mp:
            mp = 1
        idx, reg = 0, mp
        for _ in range(self.unitlen):
            if reg & 0xF:
                break
            reg >>= 4
            idx += 1
        if idx >= self.unitlen:
            raise ValueError('illegal map')
        offsets, gaps, first, reg = [], 0, True, mp
        for _ in range(self.unitlen):
            if reg & 0xF:
                offsets.append(idx + (reg & 0xF) - 1 + gaps)
                first = False
            elif not first:
                gaps += 1
            reg >>= 4
        pos = 0
        need = self.romlen[idx] + (len(buf) // len(offsets)) * self.unitlen + self.unitlen
        if len(self.data) < need:
            self.data += bytes(need - len(self.data))
        while pos < len(buf):
            for o in offsets:
                self.data[self.romlen[idx] + o] = buf[pos]
                pos += 1
            self.romlen[idx] += self.unitlen

    def result(self):
        return bytes(self.data[:self.romlen[0]]), self.md5.hexdigest()


def load_part(ld, part, zips, mp):
    repeat = int(part.get('repeat', '1'), 0)
    if part.get('name'):
        data = zips.read(part.get('name'), part.get('crc'))
        start = int(part.get('offset', '0'), 0)
        length = int(part.get('length', '0'), 0)
        data = data[start:]
        if length > 0:
            data = data[:length]
    else:
        data = bytes.fromhex(''.join((part.text or '').split()))
    for _ in range(repeat):
        ld.rom_data(data, mp)


def load_rom(rom, zips):
    ld = Loader()
    for node in rom:
        if node.tag == 'interleave':
            out = int(node.get('output'))
            inp = int(node.get('input', '8'))
            ld.unitlen = out // inp
            for i in range(1, 8):
                ld.romlen[i] = ld.romlen[0]
            for part in node:
                load_part(ld, part, zips, int(part.get('map', '0'), 16))
            ld.unitlen = 1
        elif node.tag == 'part':
            load_part(ld, node, zips, 0)
            ld.unitlen = 1
    return ld.result()


def header(image, cfg):
    """The 4 KB header for an image and its nine configuration bytes."""
    return (struct.pack('>II', MAGIC, len(image)) + bytes(cfg[:9]).ljust(9, b'\0')).ljust(HDR_BYTES, b'\0')


def pack(mra_path, zips, check_md5=True):
    """(file bytes, game id, image length, setname, config bytes) for one MRA."""
    root = ET.parse(mra_path).getroot()
    streams = {}
    for rom in root.findall('rom'):
        idx = int(rom.get('index'))
        if idx not in (0, 1):
            continue
        data, md5 = load_rom(rom, zips)
        want = rom.get('md5')
        if idx == 0 and want and want.lower() != md5 and check_md5:
            raise ValueError('index 0: md5 %s, the MRA expects %s (wrong or incomplete zip?)' % (md5, want))
        streams[idx] = data
    for need in (0, 1):
        if need not in streams:
            raise ValueError('the MRA has no <rom index="%d">' % need)
    if len(streams[1]) < 9:
        raise ValueError('<rom index="1"> has %d bytes, the core needs 9' % len(streams[1]))
    image, cfg = streams[0], streams[1][:9]
    if len(image) != IMAGE_BYTES and check_md5:
        print('warning: %s: image is 0x%X bytes (every G1 set is 0x%X)' % (mra_path, len(image), IMAGE_BYTES))
    return header(image, cfg) + image, cfg[0], len(image), root.findtext('setname'), cfg


def load_table(root=ROOT):
    with open(os.path.join(root, 'dist', 'games.json'), encoding='utf-8') as f:
        return json.load(f)


def core_for(table, game_id):
    return next((c for c in table['cores'] if game_id in c['game_ids']), None)


def expand_zips(paths):
    out = []
    for z in paths:
        out += sorted(glob.glob(os.path.join(z, '*.zip'))) if os.path.isdir(z) else [z]
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument('--mra', help="the game's MRA")
    src.add_argument('--all', metavar='FOLDER', help='every MRA under this folder')
    ap.add_argument('--zips', required=True, nargs='+', help='MAME zip files, or folders holding them')
    ap.add_argument('-o', '--out', help='output file (default: <setname>.rom); with --mra only')
    ap.add_argument('--release', help="release folder: write Assets/<the game's platform>/common/<setname>.rom in it")
    a = ap.parse_args()

    try:
        zips = RomZips(expand_zips(a.zips))
    except (zipfile.BadZipFile, OSError) as e:
        sys.exit('error: %s' % e)
    table = load_table()
    mras = [a.mra] if a.mra else sorted(glob.glob(os.path.join(a.all, '**', '*.mra'), recursive=True))
    failed = 0
    for mra in mras:
        try:
            data, game_id, n0, setname, cfg = pack(mra, zips)
        except (ValueError, FileNotFoundError) as e:
            print('%s: error: %s' % (mra, e))
            failed += 1
            continue
        core = core_for(table, game_id)
        if a.release:
            if core is None:
                print('%s: error: no core in dist/games.json runs game id %d' % (mra, game_id))
                failed += 1
                continue
            folder = os.path.join(a.release, 'Assets', core['platform'], 'common')
            os.makedirs(folder, exist_ok=True)
            out = os.path.join(folder, os.path.basename(a.out) if (a.out and a.mra) else '%s.rom' % setname)
        else:
            out = (a.out if a.mra else None) or ('%s.rom' % setname)
        with open(out, 'wb') as f:
            f.write(data)
        print('%s: %s (game id %d), Slapstic %d, image %d bytes, file %d bytes%s'
              % (out, GAMES.get(game_id, '?'), game_id, cfg[1], n0, len(data),
                 ', runs on %s.%s' % (table['author'], core['shortname']) if core else ''))
    if failed:
        sys.exit('%d of %d MRA(s) failed' % (failed, len(mras)))


if __name__ == '__main__':
    main()
