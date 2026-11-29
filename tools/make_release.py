#!/usr/bin/env python3
"""
make_release.py - lay the cores out as they go on the Pocket's SD card

One Pocket core per game (dist/games.json), each running its own bitstream, the Quartus
revision of the same name (src/fpga/AtariG1.qpf: AtariG1_PitFight, AtariG1_Hydra):

    make_release.py                           every core whose .rbf is in src/fpga/output_files
    make_release.py --cores AtariG1_Hydra     only some (comma separated)
    make_release.py --rbf AtariG1_Hydra=path/to/AtariG1_Hydra.rbf   a bitstream from elsewhere
    make_release.py --zip                     also one zip per core, Analogue's naming
                                              (Gm0rk.AtariG1_PitFight_0.3.0_2026-11-29.zip)
    make_release.py --profile                 rewrite pocket_release.json (pocket_packager's
                                              profile) from dist/games.json

writes, for each core whose bitstream is found:
    release/Cores/Gm0rk.<shortname>/   core.json, input.json, interact.json made for the game
                                       (dist/games.json: name, platform, button names, settings),
                                       data.json video.json audio.json variants.json info.txt
                                       as they are, icon.bin, bitstream.rbf_r (bits reversed)
    release/Platforms/<platform>.json, release/Platforms/_images/<platform>.bin
    release/Assets/<platform>/common/   (the game's .rom files: pocket_rom_pack.py --release)

Copy Cores, Platforms and Assets onto the SD card's root.

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import argparse
import json
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHARED = ['data.json', 'video.json', 'audio.json', 'variants.json', 'info.txt']   # the same for every core
REVERSE = bytes(int('{:08b}'.format(i)[::-1], 2) for i in range(256))

# Analogue's limits (core-definition-files pages)
LIMITS = {'shortname': 31, 'description': 63, 'author': 31, 'button': 19, 'platform': 15, 'name': 31}


def load_table(root=ROOT):
    with open(os.path.join(root, 'dist', 'games.json'), encoding='utf-8') as f:
        return json.load(f)


def core_dir_name(table, core):
    return '%s.%s' % (table['author'], core['shortname'])


def bitstream_name(table, core):
    return table['bitstreams'][core['bitstream']]


def read_json(root, name):
    with open(os.path.join(root, name), encoding='utf-8') as f:
        return json.load(f)


def check_limits(table, core):
    problems = []
    if len(core['shortname']) > LIMITS['shortname']:
        problems.append('shortname over %d characters' % LIMITS['shortname'])
    if len(core['description']) > LIMITS['description']:
        problems.append('description over %d characters' % LIMITS['description'])
    if len(core['name']) > LIMITS['name']:
        problems.append('platform name over %d characters' % LIMITS['name'])
    p = core['platform']
    if len(p) > LIMITS['platform'] or not all(ch.islower() or ch.isdigit() or ch == '_' for ch in p) or p[0] == '_':
        problems.append('platform id "%s": 15 characters of a-z, 0-9, _ at most, not starting with _' % p)
    for key, name in core['buttons']:
        if len(name) > LIMITS['button']:
            problems.append('button name "%s" over %d characters' % (name, LIMITS['button']))
    if len(core['buttons']) > 8:
        problems.append('more than 8 button mappings')
    return problems


def core_files(root, table, core):
    """({file name: JSON text} of the three files made for one core, the platform's JSON text)."""
    cj = read_json(root, 'core.json')
    md = cj['core']['metadata']
    md['shortname'] = core['shortname']
    md['description'] = core['description']
    md['author'] = table['author']
    md['platform_ids'] = [core['platform']]

    ij = read_json(root, 'input.json')
    maps = [{'id': i, 'name': name, 'key': key} for i, (key, name) in enumerate(core['buttons'])]
    ij['input']['controllers'] = [{'type': 'default', 'mappings': maps}]

    xj = read_json(root, 'interact.json')
    want = core.get('interact')
    if want is not None:
        xj['interact']['variables'] = [v for v in xj['interact']['variables'] if v.get('name') in want]

    pj = {'platform': {'category': table['category'], 'name': core['name'], 'year': core['year'],
                       'manufacturer': table['manufacturer']}}
    dump = lambda d: json.dumps(d, indent=4) + '\n'
    return {'core.json': dump(cj), 'input.json': dump(ij), 'interact.json': dump(xj)}, dump(pj)


def platform_image(root, table, core):
    own = os.path.join(root, 'dist', 'platforms', '_images', core['platform'] + '.bin')
    return own if os.path.isfile(own) else os.path.join(root, 'dist', 'platforms', '_images', table['placeholder_image'])


def lay_out(root, table, rbfs, out, only=None, log=print, make_zip=False):
    """rbfs: {bitstream name: .rbf path}. Lays out every core (or those in only) whose
    bitstream is given. Returns the list of cores laid out."""
    done = []
    for core in table['cores']:
        if only and core['shortname'] not in only:
            continue
        rbf = rbfs.get(bitstream_name(table, core))
        if not rbf:
            continue
        problems = check_limits(table, core)
        if problems:
            raise ValueError('%s: %s' % (core['shortname'], '; '.join(problems)))
        cname = core_dir_name(table, core)
        cdir = os.path.join(out, 'Cores', cname)
        os.makedirs(cdir, exist_ok=True)
        os.makedirs(os.path.join(out, 'Platforms', '_images'), exist_ok=True)
        os.makedirs(os.path.join(out, 'Assets', core['platform'], 'common'), exist_ok=True)
        made, plat = core_files(root, table, core)
        for name, text in made.items():
            with open(os.path.join(cdir, name), 'w', encoding='utf-8', newline='\n') as f:
                f.write(text)
        for name in SHARED:
            shutil.copy(os.path.join(root, name), cdir)
        shutil.copy(os.path.join(root, 'dist', 'icon.bin'), cdir)
        with open(os.path.join(out, 'Platforms', core['platform'] + '.json'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(plat)
        shutil.copy(platform_image(root, table, core), os.path.join(out, 'Platforms', '_images', core['platform'] + '.bin'))
        with open(rbf, 'rb') as f:
            data = f.read()
        with open(os.path.join(cdir, 'bitstream.rbf_r'), 'wb') as f:
            f.write(data.translate(REVERSE))
        log('%s: %s, platform %s (bitstream %s, %d bytes)' % (cname, core['name'], core['platform'],
                                                             os.path.basename(rbf), len(data)))
        if make_zip:
            md = json.loads(made['core.json'])['core']['metadata']
            zname = os.path.join(out, '%s_%s_%s.zip' % (cname, md['version'], md['date_release']))
            with zipfile.ZipFile(zname, 'w', zipfile.ZIP_DEFLATED) as z:
                for sub in (os.path.join('Cores', cname),):
                    for fn in sorted(os.listdir(os.path.join(out, sub))):
                        z.write(os.path.join(out, sub, fn), os.path.join(sub, fn).replace(os.sep, '/'))
                for fn in (os.path.join('Platforms', core['platform'] + '.json'),
                           os.path.join('Platforms', '_images', core['platform'] + '.bin')):
                    z.write(os.path.join(out, fn), fn.replace(os.sep, '/'))
                z.writestr('Assets/%s/common/' % core['platform'], '')
            log('  %s' % zname)
        done.append(core)
    return done


def packager_profile(root, table):
    """pocket_release.json for pocket_packager (the universal Pocket release packager), made
    from dist/games.json so the two cannot drift apart."""
    cores = []
    for core in table['cores']:
        made, plat = core_files(root, table, core)
        cj, ij = json.loads(made['core.json']), json.loads(made['input.json'])
        md = cj['core']['metadata']
        cores.append({
            'source': '.',
            'bitstream': 'src/fpga/output_files/%s.rbf' % bitstream_name(table, core),
            'game_ids': core['game_ids'],
            'patch': {
                'core.json': {'core': {'metadata': {k: md[k] for k in ('shortname', 'description', 'author', 'platform_ids')}}},
                'input.json': ij,
                'interact.json': {'interact': {'variables': {'$keep': {'name': core['interact']}}}},
            },
            'platform': json.loads(plat)['platform'],
            'platform_image': os.path.relpath(platform_image(root, table, core), root).replace(os.sep, '/'),
        })
    return {
        'name': '%s.AtariG1' % table['author'],
        'zip_name': '{name}_{version}',
        'fallback_image': 'dist/platforms/_images/%s' % table['placeholder_image'],
        'cores': cores,
        'roms': {'plugin': 'tools/g1_rom_format.py'},
        'copy': ['dist/assets'],
    }


def main():
    table = load_table()
    names = [c['shortname'] for c in table['cores']]
    ap = argparse.ArgumentParser(description='Lay the per-game cores out for the SD card.')
    ap.add_argument('--rbf', action='append', default=[], metavar='REVISION=PATH',
                    help='a bitstream: the Quartus revision (%s) and its .rbf' % ', '.join(table['bitstreams'].values()))
    ap.add_argument('--rbf-dir', default=os.path.join(ROOT, 'src', 'fpga', 'output_files'),
                    help='where to look for <revision>.rbf (default: src/fpga/output_files)')
    ap.add_argument('--cores', help='only these cores, comma separated (%s)' % ','.join(names))
    ap.add_argument('--out', default='release')
    ap.add_argument('--zip', action='store_true', help="also one zip per core (Analogue's naming)")
    ap.add_argument('--profile', action='store_true',
                    help="write pocket_release.json (pocket_packager's profile) from dist/games.json, and stop")
    a = ap.parse_args()

    if a.profile:
        with open(os.path.join(ROOT, 'pocket_release.json'), 'w', encoding='utf-8', newline='\n') as f:
            json.dump(packager_profile(ROOT, table), f, indent=2)
            f.write('\n')
        print('wrote pocket_release.json')
        return

    rbfs = {}
    for rev in table['bitstreams'].values():
        p = os.path.join(a.rbf_dir, rev + '.rbf')
        if os.path.isfile(p):
            rbfs[rev] = p
    for spec in a.rbf:
        if '=' not in spec:
            ap.error('--rbf wants REVISION=PATH')
        rev, path = spec.split('=', 1)
        if rev not in table['bitstreams'].values():
            ap.error('unknown revision %s (%s)' % (rev, ', '.join(table['bitstreams'].values())))
        if not os.path.isfile(path):
            ap.error('no file %s' % path)
        rbfs[rev] = path
    only = set(a.cores.split(',')) if a.cores else None
    if only and only - set(names):
        ap.error('unknown core(s): %s' % ', '.join(sorted(only - set(names))))
    try:
        done = lay_out(ROOT, table, rbfs, a.out, only, make_zip=a.zip)
    except ValueError as e:
        sys.exit('error: %s' % e)
    if not done:
        sys.exit('no core laid out: no bitstream found (compile a revision, or give --rbf REVISION=PATH)')
    print('%d core(s) laid out in %s' % (len(done), a.out))


if __name__ == '__main__':
    main()
