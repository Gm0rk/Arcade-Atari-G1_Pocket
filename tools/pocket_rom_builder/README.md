# Pocket ROM Builder

Builds `.rom` files for Analogue Pocket arcade cores from your MAME / HBMAME zips, using MiSTer MRA files.

An MRA describes how a game's ROM is laid out: which files, from which zips, in what order and interleaved how. Pocket ROM Builder follows those instructions the way MiSTer does and writes each game's ROM as a single file, ready for the core's folder on the SD card.

## Requirements

- Python 3.9 or newer
- PyQt6

Everything else comes with Python.

```
pip install PyQt6
```

On Windows, if `pip` isn't on your PATH, use `py -m pip install PyQt6`.

## Running it

```
python pocket_rom_builder_gui.py
```

Settings, including your folders and which games are ticked, are saved in `pocket_rom_builder_settings.json` next to the script.

## How to use it

1. **MRA folder**: pick a folder of `.mra` files. This can be one core's `mra` folder or MiSTer's whole `_Arcade` folder. Tick **Subfolders** to include `_alternatives`. The games are listed by core (the MRA's `<rbf>`).
2. **ROM folders**: click **+ Add Folder…** for your MAME zip folder, then again for HBMAME if you use it. Single zips can be added with **+ Add Zips…**.
3. **Tick the games** you want. The filter box and the **Show** menu (Ticked, Ready, Missing files, Built, Errors) help with big lists. **Select All** and **Select None** act on the games currently shown.
4. **Check Zips** (optional): shows whether every file each game needs was found. Hover the **Zips** column, or click a game, to see what's missing and where each file was found.
5. **Output**: set the **Output folder**. This is usually the core's `Assets/<platform>/common` folder on the SD card, or a folder you copy from. Check the core's readme for the folder and the file names it expects.
6. **Build ROMs**. The log lists each file written and anything that failed. Double-click a built game to open its folder.

## Output options

| Option | What it does |
|---|---|
| Sub-folder | A folder inside the output folder for each game, built from MRA fields: `{core}`, `{setname}`, `{parent}`, `{name}`, `{year}`, `{manufacturer}`. For example, `Assets/{core}/common` when building for several cores at once. Leave it empty to write straight into the output folder. |
| File names | Game name (`Mortal Kombat II (rev L4.2).rom`), set name (`mk2.rom`) or the MRA's file name. |
| Extension | `.rom` by default. Use whatever the core's data slot accepts. |
| ROM index | Which of the MRA's `<rom index="…">` sections to build. Most cores want `0`. List more as `0,1`, then choose between one file each (`name.0.rom`, `name.1.rom`) or one joined file. |
| Skip games already built | Leaves a game alone if its file is already in the output folder. |
| Build even if the MD5 differs | Writes the file even when its MD5 doesn't match the MRA's, with a warning in the log. |

## How ROM files are found

- Each file is looked for only in the zips its MRA names (`zip="mk2.zip|mk2r32.zip"`, or a part's own `zip`), first by CRC and then by name, the same way MiSTer does.
- Only those zips are opened, so pointing at a full MAME set is fine.
- Merged, split and non-merged sets all work, and so do BIOS zips.
- If the same zip name is in both your MAME and HBMAME folders, both are searched.
- **Deep search** handles zips that are renamed or packed differently from MAME: if a file isn't in the named zips, it's found by CRC in any zip. This is slow on a full set, because every zip is opened once.

## When a game won't build

| Message | Meaning |
|---|---|
| `missing 2 of 9 (no neogeo.zip)` | Those files aren't in your zips. Usually a zip is missing, or your set is too old or too new for the MRA. |
| `1 wrong version` | A file with the right name is there but its CRC differs, so it's a different version of the ROM. |
| `md5 … the MRA expects …` | The files were all found, but the assembled ROM doesn't match the MRA's MD5. |
| `no rom index 1` | The MRA has no such section. Change **ROM index**. |
