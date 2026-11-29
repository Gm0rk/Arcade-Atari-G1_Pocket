"""G1P1 header + image 0 (Atari G1)

ROM format plug-in for pocket_packager.py: the .rom for the Atari G1 core's data slot 0
(see rtl/pocket/g1_pocket_dl.sv), all words 32-bit big-endian:

    0x0000  header (4 KB): "G1P1", the image length, the MRA's nine configuration
            bytes (<rom index="1">) from bit 31 of word 2, zeros
    0x1000  image 0 (<rom index="0">), 0x390600 bytes for every set

The first configuration byte is the game id (0 Hydra, 1 Pit Fighter). The core that
runs a game is the profile entry whose "game_ids" holds its id; each game has its own
bitstream, which refuses the other game's file.

The same bytes as tools/pocket_rom_pack.py (sim_pocket/pack/plugin_check.py compares them).

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import struct

INDEXES = (0, 1)
MAGIC = 0x47315031          # "G1P1"
HDR_BYTES = 0x1000


def config(streams):
    t = streams.get(1)
    return bytes(t[:9]) if t is not None and len(t) >= 9 else None


def build(streams, mra):
    cfg = config(streams)
    if cfg is None:
        raise ValueError('<rom index="1"> holds no configuration (9 bytes)')
    img = bytes(streams[0])
    hdr = (struct.pack('>II', MAGIC, len(img)) + cfg).ljust(HDR_BYTES, b'\0')
    return hdr + img


def _platform_id(c):
    """A profile entry's platform id: "platform" if it is the id, else the core.json patch's."""
    p = c.get('platform')
    if isinstance(p, str):
        return p
    try:
        return c['patch']['core.json']['core']['metadata']['platform_ids'][0]
    except (KeyError, IndexError, TypeError):
        return c.get('platform_id')


def platform(streams, mra, cores):
    cfg = config(streams)
    if cfg is None:
        return None             # index 1 needs the zips: decided when packing
    for c in cores:
        if cfg[0] in c.get('game_ids', ()):
            return _platform_id(c)
    raise ValueError('game id %d: no core in the profile runs it' % cfg[0])


def describe(streams, mra):
    cfg = config(streams)
    if cfg is None:
        return ''
    return '%s, Slapstic %d' % ({0: 'Hydra', 1: 'Pit Fighter'}.get(cfg[0], 'game %d' % cfg[0]), cfg[1])
