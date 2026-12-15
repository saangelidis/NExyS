#!/usr/bin/env python3
"""Convert an iNES / NES 2.0 ROM (.nes) into the hex files nes_top loads.

    python3 tools/nes2hex.py "roms/Game.nes" [-o OUTDIR]

Writes, next to the ROM unless -o is given (format: see ram.vhd):
    <name>_prg.hex   32 KB for PRG_FILE, $8000 first (16 KB games are doubled,
                     so PRG_ADDR_WIDTH can stay at 15)
    <name>_chr.hex   8 KB for CHR_FILE (not written for CHR RAM games)
and prints the Vivado Tcl command that sets the matching nes_top generics.

Only mapper 0 (NROM) works: nes_top has no bank switching.
"""
import argparse
import re
import sys
from pathlib import Path

PRG_SIZE = 0x8000
CHR_SIZE = 0x2000


class RomError(Exception):
    pass


def parse_nes(data):
    """Return (prg, chr, vertical_mirroring); chr is empty for CHR RAM games."""
    if len(data) < 16 or data[:4] != b"NES\x1a":
        raise RomError("not an iNES file (bad header)")
    flags6, flags7 = data[6], data[7]
    nes2 = flags7 & 0x0C == 0x08
    mapper = flags6 >> 4
    # Old dumps have junk text in bytes 7-15; then only byte 6 can be trusted.
    if nes2 or not any(data[12:16]):
        mapper |= flags7 & 0xF0
    if nes2:
        mapper |= (data[8] & 0x0F) << 8
    if mapper != 0:
        raise RomError(f"mapper {mapper} is not supported, only mapper 0 (NROM)")
    if flags6 & 0x08:
        raise RomError("four-screen mirroring is not supported")

    prg_len, chr_len = data[4] * 0x4000, data[5] * 0x2000
    if prg_len not in (0x4000, PRG_SIZE) or chr_len not in (0, CHR_SIZE) or (nes2 and data[9]):
        raise RomError("ROM size does not fit NROM (16/32 KB PRG, 0/8 KB CHR)")

    start = 16 + (512 if flags6 & 0x04 else 0)      # skip the trainer
    end = start + prg_len + chr_len
    if len(data) < end:
        raise RomError(f"file is truncated: {len(data)} bytes, header says {end}")
    prg = data[start:start + prg_len]
    return prg * (PRG_SIZE // prg_len), data[start + prg_len:end], bool(flags6 & 0x01)


def write_hex(path, data):
    path.write_bytes("".join(f"{b:02X}\n" for b in data).encode("ascii"))


def vivado_path(path):
    """Absolute path as Vivado sees it: /mnt/c/... under WSL becomes C:/..."""
    p = path.resolve().as_posix()
    return re.sub(r"^/mnt/([a-z])/", lambda m: m[1].upper() + ":/", p)


def main():
    ap = argparse.ArgumentParser(description="Convert a .nes ROM to nes_top hex files.")
    ap.add_argument("rom", type=Path)
    ap.add_argument("-o", "--outdir", type=Path, help="default: the ROM's directory")
    args = ap.parse_args()

    # no spaces or punctuation in the names: they end up in Vivado generics
    name = re.sub(r"[^A-Za-z0-9]+", "_", re.sub(r"[(\[].*?[)\]]", "", args.rom.stem)).strip("_").lower()
    name = name or "rom"
    outdir = args.outdir or args.rom.parent
    try:
        prg, chr_rom, vertical = parse_nes(args.rom.read_bytes())
        outdir.mkdir(parents=True, exist_ok=True)
        prg_path, chr_path = outdir / f"{name}_prg.hex", outdir / f"{name}_chr.hex"
        write_hex(prg_path, prg)
        if chr_rom:
            write_hex(chr_path, chr_rom)
    except (RomError, OSError) as e:
        sys.exit(f"error: {e}")

    generics = [f'PRG_FILE="{vivado_path(prg_path)}"']
    if chr_rom:
        generics.append(f'CHR_FILE="{vivado_path(chr_path)}"')
    else:
        generics.append('CHR_FILE=""')      # CHR RAM: the game uploads its own tiles
    generics.append(f"MIRROR_VERTICAL={'true' if vertical else 'false'}")

    print(f"wrote {prg_path}")
    print(f"wrote {chr_path}" if chr_rom else "no CHR ROM (the game uses CHR RAM)")
    print(f"mirroring: {'vertical' if vertical else 'horizontal'}, "
          f"reset vector: ${prg[0x7FFD]:02X}{prg[0x7FFC]:02X}")
    print("\nVivado Tcl console:")
    print(f"set_property generic {{{' '.join(generics)}}} [current_fileset]")


if __name__ == "__main__":
    main()
