# Tower of Cards

An original deckbuilding roguelike for NExyS, in the style of Slay the Spire:
climb 12 floors, build a deck from card rewards, and beat the dragon on floor 13.

![](../screenshots/tower_of_cards.png)

## Playing on the board

The built ROM is checked in: `roms/tower_of_cards.nes` and `roms/tower_of_cards_prg.hex`.
It is a mapper 0 game with **CHR RAM**: it uploads its own tiles through `$2006/$2007`,
so there is no CHR hex file. In the Vivado Tcl console (adjust the path):

```tcl
set_property generic {PRG_FILE="C:/Users/jackg/Documents/vivado/NExyS/roms/tower_of_cards_prg.hex" CHR_FILE="" MIRROR_VERTICAL=false} [current_fileset]
```

It uses only official opcodes and doesn't need an APU, because NExyS doesn't map one.
It renders everything to nametable 0 with scroll 0,0.

## How to play

| Key (PmodKYPD) | Button | Use |
|---|---|---|
| 2 / 5 | Up / Down | move the cursor |
| 4 / 6 | Left / Right | pick a path on the map |
| C | A | play a card, choose |
| E | B | end turn, back |
| A | Select | look at your deck (on the map) |
| B | Start | start a run |

* **Map:** each floor has 4 rooms. You can move to the room above or the one diagonally
  left or right of it. The rooms are Fight, Elite (harder fight that also gives a relic),
  Rest (heal 30% or upgrade a card), Shop (buy cards, remove a card) and Treasure (a relic).
  Floor 6 is always treasure and floor 12 is always a rest site.
* **Combat:** you get 3 energy and 5 cards each turn. Cards cost the number on their left.
  The enemy shows its next move (ATK n, BLOCK, BUFF, DEBUFF) next to it. Block absorbs
  damage and resets at the start of your turn.
  STR adds to every hit. WK (weak) deals 25% less damage. VU (vulnerable) takes 50% more.
* **Cards:** red cards are attacks, blue are skills and white are powers. Powers stay in
  effect for the rest of the fight, and EXHAUST cards are gone until the fight ends.
  Upgraded cards end in `+`.

## Building

```
python3 game/build.py
```

This needs Python 3 with Pillow. `build.py` draws the font, icons and pixel art, then writes the
card, enemy and relic tables (`CARDS`, `ENEMIES` and `RELICS` in `build.py`, where the game
is balanced) to `game/build/`. It then assembles `game/main.s` with `tools/asm6502.py` and
writes the `.nes` and hex files through `tools/nes2hex.py`.

To try a build without the FPGA:

```
python3 tools/nesemu.py roms/tower_of_cards.nes --frames 200 --press "60:start 120:a" --shot out.png
```

`nesemu.py` is a small NES model for testing. It stops on undocumented opcodes, as
`cpu_top` does. It also reports `$2006/$2007` writes made while the PPU is rendering
outside vblank, because those would corrupt the picture on the real PPU.
