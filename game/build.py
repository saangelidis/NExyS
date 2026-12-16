#!/usr/bin/env python3
"""Build TOWER OF CARDS (an original deckbuilding roguelike) for NExyS.

    python3 game/build.py

1. draws the tiles (font, icons, player and enemy art) with Pillow; the game
   is CHR RAM, so they go in PRG and the game uploads them to the PPU,
2. writes game/build/data.s: card, enemy, relic tables and art tile maps,
3. assembles game/main.s with tools/asm6502.py,
4. writes roms/tower_of_cards.nes (mapper 0, 32 KB PRG, 8 KB CHR RAM) and the
   hex files nes_top loads, via tools/nes2hex.py.

Tables of cards, enemies and relics live here (CARDS, ENEMIES, RELICS), so
balancing the game means editing this file and rebuilding.
"""
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "tools"))
import asm6502  # noqa: E402

# ------------------------------------------------------------------ font
FONT = {
    " ": [], "!": ["..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."],
    "'": ["..#..", "..#..", ".#...", ".....", ".....", ".....", "....."],
    "(": ["...#.", "..#..", ".#...", ".#...", ".#...", "..#..", "...#."],
    ")": [".#...", "..#..", "...#.", "...#.", "...#.", "..#..", ".#..."],
    "*": [".....", "#.#.#", ".###.", "#####", ".###.", "#.#.#", "....."],
    "+": [".....", "..#..", "..#..", "#####", "..#..", "..#..", "....."],
    ",": [".....", ".....", ".....", ".....", "..##.", "..#..", ".#..."],
    "-": [".....", ".....", ".....", "#####", ".....", ".....", "....."],
    ".": [".....", ".....", ".....", ".....", ".....", ".##..", ".##.."],
    "/": ["....#", "...#.", "...#.", "..#..", ".#...", ".#...", "#...."],
    "0": [".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."],
    "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "2": [".###.", "#...#", "....#", "..##.", ".#...", "#....", "#####"],
    "3": [".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."],
    "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
    "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
    "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
    "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
    "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
    "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."],
    ":": [".....", ".##..", ".##..", ".....", ".##..", ".##..", "....."],
    "=": [".....", ".....", "#####", ".....", "#####", ".....", "....."],
    ">": [".#...", "..#..", "...#.", "....#", "...#.", "..#..", ".#..."],
    "<": ["...#.", "..#..", ".#...", "#....", ".#...", "..#..", "...#."],
    "?": [".###.", "#...#", "....#", "...#.", "..#..", ".....", "..#.."],
    "%": ["##...", "##..#", "...#.", "..#..", ".#...", "#..##", "...##"],
    "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
    "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
    "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
    "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
    "F": ["#####", "#....", "#....", "####.", "#....", "#....", "#...."],
    "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"],
    "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
    "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
    "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
    "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
    "N": ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"],
    "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
    "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
    "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
    "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
    "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
    "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
    "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"],
    "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
    "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
    "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
}

# 8x8 icons, '.'=0 '1' '2' '3' colours
ICONS = {
    0x01: ["11......", "1211....", "122211..", "12222211", "12222211", "122211..", "1211....", "11......"],  # cursor
    0x02: [".11.11..", "1221221.", "1222221.", "1222221.", ".12221..", "..121...", "...1....", "........"],  # heart
    0x03: ["1111111.", "1222221.", "1222221.", "1222221.", ".12221..", ".12221..", "..121...", "...1...."],  # shield
    0x04: ["....11..", "...11...", "..11....", ".111111.", "....11..", "...11...", "..11....", ".1......"],  # energy
    0x05: [".......1", "......1.", ".....1..", "1...1...", ".1.1....", "..1.....", ".1.1....", "1...1..."],  # sword
    0x06: [".11111..", "1111111.", "1..1..1.", "1..1..1.", "1111111.", ".11.11..", ".1.1.1..", "........"],  # skull
    0x07: ["...1....", "...11...", "..1211..", ".11221..", ".12221..", "1222221.", ".12221..", "1.1.1.1."],  # fire
    0x08: ["...1....", ".11111..", "1..1....", ".1111...", "...1.1..", "11111...", "...1....", "........"],  # $
    0x09: [".111111.", "1222222.", "1111111.", "1221221.", "1223221.", "1222221.", "1111111.", "........"],  # chest
    0x0A: ["1..1..1.", "11.1.11.", "1111111.", "1222221.", "1212121.", "1222221.", "1111111.", "........"],  # crown
    0x0B: ["........", "..111...", ".11111..", ".11111..", ".11111..", "..111...", "........", "........"],  # visited
    0x0C: ["........", "........", "........", "...1....", "........", "........", "........", "........"],  # dot
    0x0D: ["........", "........", "........", "...22222", "...2....", "...2....", "...2....", "...2...."],  # box TL
    0x0E: ["........", "........", "........", "22222222", "........", "........", "........", "........"],  # box -
    0x0F: ["........", "........", "........", "22222...", "....2...", "....2...", "....2...", "....2..."],  # box TR
    0x10: ["...2....", "...2....", "...2....", "...2....", "...2....", "...2....", "...2....", "...2...."],  # box |
    0x11: ["...2....", "...2....", "...2....", "...22222", "........", "........", "........", "........"],  # box BL
    0x12: ["....2...", "....2...", "....2...", "22222...", "........", "........", "........", "........"],  # box BR
    0x13: ["33333331", "33333331", "33333331", "11111111", "33313333", "33313333", "33313333", "11111111"],  # brick
    0x14: ["....2...", "....2...", "....2...", "....2...", "....2...", "....2...", "....2...", "....2..."],  # box | right
    0x15: ["22222222", "22222222", "22222222", "22222222", "22222222", "22222222", "22222222", "22222222"],  # solid 2
    0x16: ["...1....", "..121...", ".12221..", "1222221.", ".12221..", "..121...", "...1....", "........"],  # gem (relic)
}
T_CURSOR, T_HEART, T_SHIELD, T_ENERGY = 0x01, 0x02, 0x03, 0x04
T_FIGHT, T_ELITE, T_REST, T_SHOP, T_CHEST, T_BOSS, T_VISITED, T_DOT = range(0x05, 0x0D)
T_BOX_TL, T_BOX_H, T_BOX_TR, T_BOX_V, T_BOX_BL, T_BOX_BR, T_BRICK, T_BOX_VR, T_SOLID, T_GEM = range(0x0D, 0x17)

ART_FIRST = 0x60          # tiles $60-$FF of each pattern table hold art


def font_tile(ch):
    rows = FONT[ch]
    px = [[0] * 8 for _ in range(8)]
    for y, r in enumerate(rows):
        for x, c in enumerate(r):
            if c == "#":
                px[y][x + 1] = 1
    return px


def icon_tile(rows):
    return [[0 if c == "." else int(c) for c in r] for r in rows]


def encode(px):
    lo = bytes(sum(((px[y][x] & 1) << (7 - x)) for x in range(8)) for y in range(8))
    hi = bytes(sum((((px[y][x] >> 1) & 1) << (7 - x)) for x in range(8)) for y in range(8))
    return lo + hi


# ------------------------------------------------------------------ art
# Each picture is a 64x64 'P' image with colour indices 0-3, cut into tiles.
def canvas(w=64, h=64):
    im = Image.new("P", (w, h), 0)
    return im, ImageDraw.Draw(im)


def art_slime():
    im, d = canvas()
    d.ellipse((8, 22, 56, 70), fill=1)
    d.ellipse((10, 24, 54, 68), fill=2)
    d.rectangle((0, 58, 63, 63), fill=0)
    d.line((8, 58, 56, 58), fill=1)
    d.ellipse((16, 28, 26, 36), fill=3)
    d.ellipse((22, 38, 28, 46), fill=0)
    d.ellipse((36, 38, 42, 46), fill=0)
    d.point((24, 40), fill=3)
    d.point((38, 40), fill=3)
    d.arc((26, 44, 38, 52), 20, 160, fill=1)
    return im


def art_bat():
    im, d = canvas()
    d.polygon([(32, 26), (2, 14), (8, 26), (4, 32), (12, 34), (10, 42), (30, 36)], fill=1)
    d.polygon([(32, 26), (62, 14), (56, 26), (60, 32), (52, 34), (54, 42), (34, 36)], fill=1)
    d.polygon([(30, 28), (8, 18), (12, 27), (9, 32), (16, 33), (15, 38), (30, 34)], fill=2)
    d.polygon([(34, 28), (56, 18), (52, 27), (55, 32), (48, 33), (49, 38), (34, 34)], fill=2)
    d.ellipse((24, 22, 40, 44), fill=1)
    d.ellipse((26, 24, 38, 42), fill=2)
    d.polygon([(26, 24), (24, 16), (30, 23)], fill=1)
    d.polygon([(38, 24), (40, 16), (34, 23)], fill=1)
    d.rectangle((28, 29, 30, 31), fill=3)
    d.rectangle((34, 29, 36, 31), fill=3)
    d.point((30, 36), fill=3)
    d.point((34, 36), fill=3)
    return im


def art_imp():
    im, d = canvas()
    d.ellipse((18, 36, 46, 62), fill=1)
    d.ellipse((20, 38, 44, 60), fill=2)
    d.ellipse((16, 14, 48, 42), fill=1)
    d.ellipse((18, 16, 46, 40), fill=2)
    d.polygon([(18, 20), (8, 6), (24, 16)], fill=1)
    d.polygon([(46, 20), (56, 6), (40, 16)], fill=1)
    d.rectangle((23, 24, 28, 28), fill=3)
    d.rectangle((36, 24, 41, 28), fill=3)
    d.point((26, 26), fill=0)
    d.point((38, 26), fill=0)
    d.line((26, 34, 38, 34), fill=1)
    d.line((28, 35, 29, 37), fill=3)
    d.line((36, 35, 35, 37), fill=3)
    d.line((48, 40, 58, 22), fill=3, width=2)
    d.polygon([(56, 16), (61, 24), (54, 23)], fill=3)
    d.ellipse((44, 40, 52, 48), fill=2)
    return im


def art_goblin():
    im, d = canvas()
    d.rectangle((20, 38, 44, 60), fill=1)
    d.rectangle((22, 40, 42, 58), fill=3)
    d.line((22, 48, 42, 48), fill=1)
    d.ellipse((18, 10, 46, 40), fill=1)
    d.ellipse((20, 12, 44, 38), fill=2)
    d.polygon([(20, 24), (4, 16), (20, 30)], fill=2)
    d.polygon([(44, 24), (60, 16), (44, 30)], fill=2)
    d.line((26, 22, 30, 24), fill=1)
    d.line((38, 22, 34, 24), fill=1)
    d.rectangle((27, 25, 29, 27), fill=3)
    d.rectangle((35, 25, 37, 27), fill=3)
    d.line((26, 32, 38, 32), fill=1)
    d.point((28, 33), fill=3)
    d.point((36, 33), fill=3)
    d.line((8, 62, 14, 8), fill=1, width=2)
    d.polygon([(11, 2), (16, 12), (9, 11)], fill=3)
    d.ellipse((10, 40, 20, 50), fill=2)
    return im


def art_mushroom():
    im, d = canvas()
    d.rectangle((22, 34, 42, 60), fill=1)
    d.rectangle((24, 34, 40, 58), fill=3)
    d.pieslice((4, 6, 60, 58), 180, 360, fill=1)
    d.pieslice((6, 8, 58, 56), 180, 360, fill=2)
    d.ellipse((14, 14, 22, 22), fill=3)
    d.ellipse((30, 10, 38, 17), fill=3)
    d.ellipse((44, 18, 52, 26), fill=3)
    d.ellipse((24, 22, 30, 28), fill=3)
    d.line((6, 32, 58, 32), fill=1)
    d.rectangle((27, 40, 29, 45), fill=1)
    d.rectangle((35, 40, 37, 45), fill=1)
    d.line((29, 51, 35, 51), fill=1)
    return im


def art_skeleton():
    im, d = canvas()
    d.ellipse((20, 4, 44, 28), fill=3)
    d.rectangle((25, 24, 39, 32), fill=3)
    d.ellipse((24, 12, 30, 19), fill=0)
    d.ellipse((34, 12, 40, 19), fill=0)
    d.polygon([(32, 20), (30, 24), (34, 24)], fill=0)
    for x in range(27, 38, 3):
        d.line((x, 28, x, 31), fill=1)
    d.line((32, 32, 32, 58), fill=3, width=2)
    for y in range(36, 52, 5):
        d.arc((20, y - 2, 44, y + 6), 180, 360, fill=3)
    d.line((22, 36, 12, 48), fill=3, width=2)
    d.line((42, 36, 52, 48), fill=3, width=2)
    d.line((52, 48, 58, 20), fill=2, width=2)
    d.line((54, 30, 61, 30), fill=2)
    d.line((26, 58, 22, 63), fill=3, width=2)
    d.line((38, 58, 42, 63), fill=3, width=2)
    d.rectangle((24, 54, 40, 58), fill=1)
    return im


def art_snake():
    im, d = canvas()
    d.ellipse((6, 40, 58, 62), fill=1)
    d.ellipse((8, 42, 56, 60), fill=2)
    d.ellipse((16, 46, 48, 56), fill=1)
    d.ellipse((18, 47, 46, 55), fill=0)
    d.ellipse((12, 30, 50, 50), fill=1)
    d.ellipse((14, 32, 48, 48), fill=2)
    d.ellipse((20, 36, 42, 44), fill=0)
    d.rectangle((26, 12, 38, 38), fill=1)
    d.rectangle((28, 12, 36, 38), fill=2)
    d.ellipse((20, 2, 44, 20), fill=1)
    d.ellipse((22, 4, 42, 18), fill=2)
    d.rectangle((25, 8, 28, 10), fill=3)
    d.rectangle((36, 8, 39, 10), fill=3)
    d.line((32, 18, 32, 24), fill=3)
    d.line((32, 24, 29, 27), fill=3)
    d.line((32, 24, 35, 27), fill=3)
    for y in range(22, 38, 4):
        d.line((29, y, 35, y), fill=3)
    return im


def art_knight():
    im, d = canvas()
    d.rectangle((18, 4, 46, 30), fill=1)
    d.rectangle((20, 6, 44, 28), fill=3)
    d.rectangle((22, 14, 42, 17), fill=0)
    d.line((32, 18, 32, 27), fill=1)
    d.polygon([(32, 0), (28, 6), (36, 6)], fill=2)
    d.rectangle((14, 30, 50, 56), fill=1)
    d.rectangle((16, 32, 48, 54), fill=3)
    d.line((16, 43, 48, 43), fill=1)
    d.rectangle((18, 56, 28, 63), fill=1)
    d.rectangle((36, 56, 46, 63), fill=1)
    d.polygon([(2, 30), (16, 30), (16, 48), (9, 56), (2, 48)], fill=1)
    d.polygon([(4, 32), (14, 32), (14, 47), (9, 53), (4, 47)], fill=2)
    d.line((9, 34, 9, 50), fill=3)
    d.line((52, 56, 60, 4), fill=3, width=2)
    d.line((48, 44, 60, 46), fill=2, width=2)
    return im


def art_golem():
    im, d = canvas()
    d.rectangle((20, 2, 44, 22), fill=1)
    d.rectangle((22, 4, 42, 20), fill=2)
    d.rectangle((25, 10, 29, 13), fill=3)
    d.rectangle((35, 10, 39, 13), fill=3)
    d.rectangle((10, 22, 54, 48), fill=1)
    d.rectangle((12, 24, 52, 46), fill=2)
    d.ellipse((26, 28, 38, 40), fill=3)
    d.rectangle((0, 24, 10, 52), fill=1)
    d.rectangle((2, 26, 8, 50), fill=2)
    d.rectangle((54, 24, 63, 52), fill=1)
    d.rectangle((56, 26, 62, 50), fill=2)
    d.rectangle((14, 48, 28, 63), fill=1)
    d.rectangle((16, 48, 26, 62), fill=2)
    d.rectangle((36, 48, 50, 63), fill=1)
    d.rectangle((38, 48, 48, 62), fill=2)
    d.line((14, 30, 22, 36), fill=1)
    d.line((44, 26, 50, 40), fill=1)
    return im


def art_dragon():
    im, d = canvas()
    d.polygon([(28, 26), (0, 4), (4, 20), (0, 30), (10, 32), (6, 42), (24, 40)], fill=1)
    d.polygon([(26, 28), (4, 10), (7, 21), (4, 28), (13, 31), (11, 38), (24, 37)], fill=2)
    d.polygon([(36, 26), (63, 4), (60, 20), (63, 30), (54, 32), (58, 42), (40, 40)], fill=1)
    d.polygon([(38, 28), (59, 10), (57, 21), (60, 28), (51, 31), (53, 38), (40, 37)], fill=2)
    d.ellipse((18, 28, 46, 60), fill=1)
    d.ellipse((20, 30, 44, 58), fill=2)
    d.ellipse((25, 38, 39, 56), fill=3)
    for y in range(41, 55, 4):
        d.line((26, y, 38, y), fill=2)
    d.rectangle((26, 12, 38, 32), fill=1)
    d.rectangle((28, 12, 36, 32), fill=2)
    d.ellipse((22, 2, 42, 18), fill=1)
    d.ellipse((24, 4, 40, 16), fill=2)
    d.polygon([(24, 6), (18, 0), (27, 4)], fill=3)
    d.polygon([(40, 6), (46, 0), (37, 4)], fill=3)
    d.rectangle((26, 8, 29, 10), fill=3)
    d.rectangle((35, 8, 38, 10), fill=3)
    d.rectangle((29, 14, 35, 18), fill=1)
    d.point((30, 15), fill=3)
    d.point((34, 15), fill=3)
    d.line((44, 56, 58, 60), fill=1, width=3)
    d.polygon([(58, 56), (63, 61), (56, 63)], fill=3)
    d.rectangle((20, 58, 28, 63), fill=1)
    d.rectangle((36, 58, 44, 63), fill=1)
    return im


def art_player():
    """32x32 hero, drawn as 16 sprites."""
    im, d = canvas(32, 32)
    d.polygon([(8, 10), (4, 30), (16, 26)], fill=2)        # cape
    d.ellipse((10, 2, 22, 13), fill=1)                     # head
    d.rectangle((11, 0, 21, 5), fill=2)                    # helm
    d.rectangle((13, 6, 15, 8), fill=3)
    d.rectangle((18, 6, 20, 8), fill=3)
    d.rectangle((10, 13, 22, 24), fill=3)                  # body
    d.rectangle((10, 18, 22, 19), fill=2)                  # belt
    d.rectangle((11, 24, 14, 31), fill=1)                  # legs
    d.rectangle((18, 24, 21, 31), fill=1)
    d.line((22, 16, 30, 2), fill=3, width=2)               # sword
    d.line((21, 12, 27, 16), fill=2, width=2)
    d.rectangle((3, 14, 10, 23), fill=2)                   # shield
    d.rectangle((5, 16, 8, 21), fill=3)
    return im


def big_letters(text):
    """Title letters at 2x scale: 16x16 pictures, gold face with a dark shadow."""
    out = {}
    for ch in sorted(set(text) - {" "}):
        im, d = canvas(16, 16)
        rows = FONT[ch]
        for colour, off in ((1, 1), (3, 0)):
            for y, r in enumerate(rows):
                for x, c in enumerate(r):
                    if c == "#":
                        d.rectangle((x * 3 + off, y * 2 + 1 + off, x * 3 + 2 + off, y * 2 + 2 + off), fill=colour)
        out[ch] = im
    return out


def cut(im):
    """Image -> list of rows of tile pixel arrays."""
    w, h = im.size
    px = im.load()
    rows = []
    for ty in range(h // 8):
        row = []
        for tx in range(w // 8):
            row.append([[px[tx * 8 + x, ty * 8 + y] & 3 for x in range(8)] for y in range(8)])
        rows.append(row)
    return rows


class TileSet:
    """Unique tiles of one picture group, loaded at tile `first` of pattern table 0."""

    def __init__(self, first):
        self.first = first
        self.tiles = []
        self.index = {}

    def art(self, px):
        enc = encode(px)
        if not any(enc):
            return 0x00          # the blank tile
        if enc not in self.index:
            self.index[enc] = self.first + len(self.tiles)
            self.tiles.append(enc)
            if self.index[enc] > 0xFF:
                raise SystemExit("too many tiles")
        return self.index[enc]

    def data(self):
        return b"".join(self.tiles)


# ------------------------------------------------------------------ game data
# type: A attack, S skill, P power. rarity: 0 starter, 1 common, 2 uncommon, 3 rare.
# Fields: dmg hits blk vuln weak str draw nrg hpl spec pow exh ; "up" gives upgraded values.
SPECIALS = {None: 0, "bodyslam": 1, "entrench": 2, "anger": 3, "metal": 4, "fury": 5, "fortress": 6}
CARDS = [
    dict(name="STRIKE", cost=1, t="A", r=0, dmg=6, up=dict(dmg=9)),
    dict(name="DEFEND", cost=1, t="S", r=0, blk=5, up=dict(blk=8)),
    dict(name="BASH", cost=2, t="A", r=0, dmg=8, vuln=2, up=dict(dmg=10, vuln=3)),
    dict(name="QUICK CUT", cost=0, t="A", r=1, dmg=4, up=dict(dmg=7)),
    dict(name="TWIN STRIKE", cost=1, t="A", r=1, dmg=5, hits=2, up=dict(dmg=7)),
    dict(name="POMMEL", cost=1, t="A", r=1, dmg=9, draw=1, up=dict(dmg=10, draw=2)),
    dict(name="SHRUG OFF", cost=1, t="S", r=1, blk=8, draw=1, up=dict(blk=11)),
    dict(name="IRON WALL", cost=2, t="S", r=1, blk=13, up=dict(blk=18)),
    dict(name="CLOTHESLINE", cost=2, t="A", r=1, dmg=12, weak=2, up=dict(dmg=14, weak=3)),
    dict(name="FLURRY", cost=1, t="A", r=1, dmg=3, hits=3, up=dict(dmg=4)),
    dict(name="BODY SLAM", cost=1, t="A", r=1, spec="bodyslam", up=dict(cost=0)),
    dict(name="ANGER", cost=0, t="A", r=1, dmg=6, spec="anger", up=dict(dmg=8)),
    dict(name="INTIMIDATE", cost=0, t="S", r=2, weak=1, exh=1, up=dict(weak=2)),
    dict(name="BATTLE CRY", cost=0, t="S", r=2, draw=2, exh=1, up=dict(draw=3)),
    dict(name="BLOODLETTING", cost=0, t="S", r=2, hpl=3, nrg=2, up=dict(nrg=3)),
    dict(name="UPPERCUT", cost=2, t="A", r=2, dmg=13, weak=1, vuln=1, up=dict(weak=2, vuln=2)),
    dict(name="ENTRENCH", cost=2, t="S", r=2, spec="entrench", up=dict(cost=1)),
    dict(name="INFLAME", cost=1, t="P", r=2, str=2, up=dict(str=3)),
    dict(name="IRON SKIN", cost=1, t="P", r=2, spec="metal", pow=3, up=dict(pow=4)),
    dict(name="HEAVY BLOW", cost=2, t="A", r=2, dmg=16, up=dict(dmg=22)),
    dict(name="FURY FORM", cost=3, t="P", r=3, spec="fury", pow=2, up=dict(pow=3)),
    dict(name="FORTRESS", cost=3, t="P", r=3, spec="fortress", up=dict(cost=2)),
    dict(name="IMPERVIOUS", cost=2, t="S", r=3, blk=30, exh=1, up=dict(blk=40)),
    dict(name="EXECUTE", cost=2, t="A", r=3, dmg=20, up=dict(dmg=28)),
]
FIELDS = ["cost", "dmg", "hits", "blk", "vuln", "weak", "str", "draw", "nrg", "hpl", "pow", "exh"]
UPG = 32       # upgraded card id = base id + UPG


def card_desc(c):
    p = []
    if c.get("hpl"):
        p.append(f"LOSE {c['hpl']} HP")
    if c.get("nrg"):
        p.append(f"+{c['nrg']} ENERGY")
    if c.get("blk"):
        p.append(f"{c['blk']} BLOCK")
    sp = c.get("spec")
    if sp == "entrench":
        p.append("DOUBLE YOUR BLOCK")
    if c.get("dmg"):
        p.append(f"{c['dmg']} DMG" + (f" X{c['hits']}" if c.get("hits", 1) > 1 else ""))
    if sp == "bodyslam":
        p.append("DMG = YOUR BLOCK")
    if c.get("vuln"):
        p.append(f"{c['vuln']} VULN")
    if c.get("weak"):
        p.append(f"{c['weak']} WEAK")
    if c.get("str"):
        p.append(f"+{c['str']} STRENGTH")
    if c.get("draw"):
        p.append(f"DRAW {c['draw']}")
    if sp == "anger":
        p.append("COPY TO DISCARD")
    if sp == "metal":
        p.append(f"{c['pow']} BLOCK EACH TURN")
    if sp == "fury":
        p.append(f"+{c['pow']} STR EACH TURN")
    if sp == "fortress":
        p.append("BLOCK STAYS")
    if c.get("exh"):
        p.append("EXHAUST")
    s = ", ".join(p)
    assert len(s) <= 26, (c["name"], s)
    return s


def all_cards():
    """64 entries: base cards at 0.., upgraded at UPG.., None in gaps."""
    out = [None] * 64
    for i, c in enumerate(CARDS):
        out[i] = dict(c)
        u = dict(c)
        u.update(c.get("up", {}))
        u["name"] = c["name"] + "+"
        out[i + UPG] = u
    return out


# Enemy moves: dmg hits blk str weak vuln (weak/vuln are applied to the player).
ENEMIES = [
    dict(name="SLIME", hp=(14, 18), art=art_slime, pal=(0x0A, 0x2A, 0x3A),
         moves=[dict(dmg=7), dict(dmg=4, weak=1), dict(dmg=7)]),
    dict(name="CAVE BAT", hp=(11, 14), art=art_bat, pal=(0x03, 0x13, 0x26),
         moves=[dict(dmg=3, hits=2), dict(dmg=5, blk=4), dict(dmg=3, hits=2)]),
    dict(name="IMP", hp=(13, 16), art=art_imp, pal=(0x06, 0x16, 0x28),
         moves=[dict(dmg=6), dict(str=2), dict(dmg=5)]),
    dict(name="GOBLIN", hp=(24, 28), art=art_goblin, pal=(0x09, 0x29, 0x17),
         moves=[dict(dmg=9), dict(dmg=5, hits=2), dict(blk=8, dmg=4)]),
    dict(name="SPOREMAW", hp=(30, 34), art=art_mushroom, pal=(0x07, 0x15, 0x36),
         moves=[dict(vuln=2), dict(dmg=9), dict(dmg=12)]),
    dict(name="SKELETON", hp=(30, 34), art=art_skeleton, pal=(0x00, 0x27, 0x30),
         moves=[dict(dmg=6, hits=2), dict(blk=10, str=1), dict(dmg=13)]),
    dict(name="VIPER", hp=(26, 30), art=art_snake, pal=(0x0B, 0x1A, 0x38),
         moves=[dict(dmg=7, weak=1), dict(dmg=3, hits=3), dict(str=3)]),
    dict(name="DARK KNIGHT", hp=(62, 66), art=art_knight, pal=(0x01, 0x16, 0x10),
         moves=[dict(dmg=16), dict(blk=15, str=2), dict(dmg=7, hits=2)]),
    dict(name="STONE GOLEM", hp=(76, 80), art=art_golem, pal=(0x00, 0x17, 0x2B),
         moves=[dict(blk=20), dict(dmg=22), dict(dmg=9, vuln=2)]),
    dict(name="ASH DRAGON", hp=(150, 150), art=art_dragon, pal=(0x06, 0x16, 0x27),
         moves=[dict(str=2, blk=12), dict(dmg=5, hits=3), dict(dmg=8, weak=2), dict(dmg=20)]),
]
POOL_EASY, POOL_HARD, POOL_ELITE, BOSS = [0, 1, 2], [3, 4, 5, 6], [7, 8], 9

RELICS = [
    ("IRON RING", "START FIGHTS WITH 1 STR"),
    ("BLOOD VIAL", "HEAL 5 AFTER EACH FIGHT"),
    ("OAK SHIELD", "START FIGHTS WITH 8 BLOCK"),
    ("LUCKY COIN", "+10 GOLD PER FIGHT"),
    ("HEART STONE", "+12 MAX HP"),
    ("LANTERN", "+1 ENERGY ON TURN 1"),
    ("OLD SATCHEL", "DRAW 2 MORE ON TURN 1"),
    ("WAR HORN", "ENEMIES START 2 VULN"),
]


def asm_bytes(label, vals):
    lines = [f"{label}:"]
    vals = list(vals)
    for i in range(0, len(vals), 16):
        lines.append("    .byte " + ", ".join(f"${v & 0xFF:02X}" for v in vals[i:i + 16]))
    if not vals:
        lines.append("    ; empty")
    return "\n".join(lines)


def asm_strings(prefix, strs):
    out = [f"{prefix}_lo:", "    .lo " + ", ".join(f"{prefix}_{i}" for i in range(len(strs))),
           f"{prefix}_hi:", "    .hi " + ", ".join(f"{prefix}_{i}" for i in range(len(strs)))]
    for i, s in enumerate(strs):
        out.append(f'{prefix}_{i}: .byte "{s}", 0')
    return "\n".join(out)


def build():
    # base tiles $00-$5F: icons and font, uploaded once at power on
    base = [bytes(16)] * ART_FIRST
    for ch in FONT:
        base[ord(ch)] = encode(font_tile(ch))
    for i, rows in ICONS.items():
        base[i] = encode(icon_tile(rows))

    out = ["; generated by game/build.py - do not edit", ""]
    consts = dict(T_CURSOR=T_CURSOR, T_HEART=T_HEART, T_SHIELD=T_SHIELD, T_ENERGY=T_ENERGY,
                  T_FIGHT=T_FIGHT, T_ELITE=T_ELITE, T_REST=T_REST, T_SHOP=T_SHOP, T_CHEST=T_CHEST,
                  T_BOSS=T_BOSS, T_VISITED=T_VISITED, T_DOT=T_DOT, T_BOX_TL=T_BOX_TL, T_BOX_H=T_BOX_H,
                  T_BOX_TR=T_BOX_TR, T_BOX_V=T_BOX_V, T_BOX_BL=T_BOX_BL, T_BOX_BR=T_BOX_BR,
                  T_BRICK=T_BRICK, T_BOX_VR=T_BOX_VR, T_SOLID=T_SOLID, T_GEM=T_GEM, UPG=UPG,
                  NUM_RELICS=len(RELICS), BOSS_ID=BOSS, BASE_TILES=ART_FIRST,
                  PLAYER_FIRST=ART_FIRST, PIC_FIRST=ART_FIRST + 0x10)
    out.append(asm_bytes("base_chr", b"".join(base)))

    # player: 16 sprites, tiles $60-$6F, resident
    ps = TileSet(ART_FIRST)
    ptiles = [ps.art(px) for row in cut(art_player()) for px in row]
    assert len(ps.tiles) <= 16
    out.append(asm_bytes("player_tiles", ptiles))
    out.append(asm_bytes("player_chr", ps.data()))
    consts["PLAYER_NTILES"] = len(ps.tiles)

    # pictures from $70 up, one group at a time: each enemy, the title
    first = ART_FIRST + 0x10
    counts = []
    for i, e in enumerate(ENEMIES):
        ts = TileSet(first)
        m = [ts.art(px) for row in cut(e["art"]()) for px in row]
        counts.append(len(ts.tiles))
        out.append(asm_bytes(f"en_map_{i}", m))
        out.append(asm_bytes(f"en_chr_{i}", ts.data()))
    out.append(asm_bytes("en_ntiles", counts))
    out.append("en_chr_lo:\n    .lo " + ", ".join(f"en_chr_{i}" for i in range(len(ENEMIES))))
    out.append("en_chr_hi:\n    .hi " + ", ".join(f"en_chr_{i}" for i in range(len(ENEMIES))))
    print("enemy tiles:", counts)

    ts = TileSet(first)
    big = {ch: cut(im) for ch, im in big_letters("TOWER OF CARDS").items()}
    for word, lab in (("TOWER", "title_w1"), ("OF CARDS", "title_w2")):
        top, bot = [], []
        for c in word:
            if c == " ":
                top += [0, 0]
                bot += [0, 0]
            else:
                tl = big[c]
                top += [ts.art(tl[0][0]), ts.art(tl[0][1])]
                bot += [ts.art(tl[1][0]), ts.art(tl[1][1])]
        out.append(asm_bytes(lab + "_top", top))
        out.append(asm_bytes(lab + "_bot", bot))
        consts[lab.upper() + "_LEN"] = len(top)
    out.append(asm_bytes("title_chr", ts.data()))
    consts["TITLE_NTILES"] = len(ts.tiles)

    # cards
    cards = all_cards()
    def col(f, default=0):
        return [(c.get(f, default) if c else 0) for c in cards]
    for f in FIELDS:
        out.append(asm_bytes(f"card_{f}", col(f, 1 if f == "hits" else 0)))
    out.append(asm_bytes("card_type", [("ASP".index(c["t"]) if c else 0) for c in cards]))
    out.append(asm_bytes("card_spec", [(SPECIALS[c.get("spec")] if c else 0) for c in cards]))
    out.append(asm_bytes("card_rar", [(c["r"] if c else 0) for c in cards]))
    out.append(asm_strings("card_name", [(c["name"] if c else "") for c in cards]))
    out.append(asm_strings("card_desc", [(card_desc(c) if c else "") for c in cards]))
    for r, lab in ((1, "cards_common"), (2, "cards_uncommon"), (3, "cards_rare")):
        ids = [i for i, c in enumerate(CARDS) if c["r"] == r]
        out.append(asm_bytes(lab, ids))
        consts[lab.upper() + "_N"] = len(ids)
    consts["NUM_CARDS"] = len(CARDS)

    # enemies + moves
    moves, pats = [], []
    for e in ENEMIES:
        ids = []
        for m in e["moves"]:
            ids.append(len(moves))
            moves.append(m)
        pats.append(ids + [0xFF])
    for f in ("dmg", "hits", "blk", "str", "weak", "vuln"):
        out.append(asm_bytes(f"mv_{f}", [m.get(f, 1 if f == "hits" else 0) for m in moves]))
    out.append(asm_bytes("en_hpmin", [e["hp"][0] for e in ENEMIES]))
    out.append(asm_bytes("en_hpmax", [e["hp"][1] for e in ENEMIES]))
    out.append(asm_bytes("en_pal", [c for e in ENEMIES for c in e["pal"]]))
    out.append(asm_strings("en_name", [e["name"] for e in ENEMIES]))
    out.append("en_map_lo:\n    .lo " + ", ".join(f"en_map_{i}" for i in range(len(ENEMIES))))
    out.append("en_map_hi:\n    .hi " + ", ".join(f"en_map_{i}" for i in range(len(ENEMIES))))
    out.append("en_pat_lo:\n    .lo " + ", ".join(f"en_pat_{i}" for i in range(len(ENEMIES))))
    out.append("en_pat_hi:\n    .hi " + ", ".join(f"en_pat_{i}" for i in range(len(ENEMIES))))
    for i, p in enumerate(pats):
        out.append(asm_bytes(f"en_pat_{i}", p))
    for lab, pool in (("pool_easy", POOL_EASY), ("pool_hard", POOL_HARD), ("pool_elite", POOL_ELITE)):
        out.append(asm_bytes(lab, pool))
        consts[lab.upper() + "_N"] = len(pool)

    out.append(asm_strings("relic_name", [r[0] for r in RELICS]))
    out.append(asm_strings("relic_desc", [r[1] for r in RELICS]))

    head = [f"{k} = ${v:02X}" for k, v in consts.items()]
    build_dir = HERE / "build"
    build_dir.mkdir(exist_ok=True)
    (build_dir / "consts.s").write_text("; generated by game/build.py\n" + "\n".join(head) + "\n")
    (build_dir / "data.s").write_text("\n".join(out) + "\n")

    try:
        prg, labels = asm6502.assemble(HERE / "main.s", 0x8000, 0x8000)
    except asm6502.AsmError as e:
        raise SystemExit(f"error: {e}")
    (build_dir / "labels.txt").write_text(
        "".join(f"{v:04X} {k}\n" for k, v in sorted(labels.items(), key=lambda kv: kv[1])))
    print(f"PRG: code ends at ${labels.get('code_end', 0):04X}, data ends at ${labels.get('data_end', 0):04X}")

    header = b"NES\x1a" + bytes([2, 0, 0x00, 0x00]) + bytes(8)   # 32 KB PRG, CHR RAM, mapper 0, horizontal
    rom = ROOT / "roms" / "tower_of_cards.nes"
    rom.write_bytes(header + prg)
    print(f"wrote {rom}")
    subprocess.run([sys.executable, str(ROOT / "tools" / "nes2hex.py"), str(rom)], check=True)


if __name__ == "__main__":
    build()
