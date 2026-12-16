# NExyS: Nintendo Entertainment System in VHDL

## Project Overview

NExyS implements the Nintendo Entertainment System (NES) in VHDL on the Nexys A7-100T FPGA board. 

The design contains a 6502 CPU, a 2C02 PPU, 2 KB of CPU RAM, OAM (object attribute memory) DMA, and a controller port. We utilize a PmodKYPD hex keypad for the controller. Cartridges are loaded as hex files at synthesis time, so they are bundled in the bitstream. We have tested Super Mario Bros & Donkey Kong ROMs on the emulator.

## Expected Behavior

After programming the board, the monitor shows the game selected by the `PRG_FILE` and `CHR_FILE` generics. The NES picture is 256x240. It is doubled to 512x480 and centered in an 800x600 VGA frame. The keypad works as controller 1: the number keys 2, 4, 5 and 6 form up, down, left, & right, and the letter keys are A, B, Select and Start. The red CPU_RESET button or the D key resets the whole system. Our emulator does not support sound.

## Required Hardware and Attachments

- Nexys A7-100T FPGA board

  ![](images/nexys_a7.png "Nexys A7-100T")
- Digilent PmodKYPD 16-button keypad, plugged into Pmod header JA

  ![](images/pmod_kypd.png "PmodKYPD")
- VGA-to-HDMI adapter (or a monitor with a VGA input) and an external monitor

  ![](images/vga_to_hdmi.png "VGA to HDMI adapter")
- Micro USB cable to program and power the board

## System Design

![](images/architecture.png "NExyS block diagram")

The CPU talks to every device over one 16-bit address bus, with the address decoder (`address_decoder.vhd`) selectively activating components depending on bus address. The PPU has its own bus to it's independant memory (CHR ROM or CHR RAM).

CPU memory map:

| Address | Device |
|---|---|
| `$0000-$1FFF` | 2 KB CPU RAM (mirrored) |
| `$2000-$3FFF` | PPU registers (8 registers, mirrored) |
| `$4014` | OAM DMA |
| `$4016` | Controller strobe (write), controller 1 (read) |
| `$4017` | Controller 2 (read) |
| `$8000-$FFFF` | PRG ROM |

Everything runs on one 40 MHz clock from the Clock IP. `ppu_clkgen.vhd` makes clock enables from it: one PPU dot at about 5.39 MHz, and one CPU cycle every third dot (about 1.8 MHz), as on a real NES.

### CPU

The CPU implements all 151 official 6502 instructions and all 13 addressing modes, with cycle-accurate timing. It is made of five files:

- `alu`: addition, AND, OR, XOR and bit shifts
- `byte_register`: 8-bit register with enable, used for the CPU registers
- `bit_latch`: 1-bit register with enable, used for reset
- `instruction_decode`: turns the opcode into enumerated types and gives the ALU control and flag values
- `cpu_top`: the state machine for every instruction cycle; it holds the flags, ALU and registers, runs fetch/decode/execute/store, and handles reset and interrupts (NMI, IRQ, BRK)

### PPU

The PPU has 8 registers on the CPU bus and renders each frame from the sprites and background the CPU sets up. It is made of six files:

- `ppu`: main PPU logic; it tracks the pixel being drawn and the selected sprite or background, and handles the register interface
- `ppu_vram`: one interface for CHR RAM and CHR ROM, plus the nametables with horizontal or vertical mirroring
- `frame_buffer`: block RAM that holds the rendered frame while it is sent over VGA
- `nes_video`: fits the NES picture into the VGA frame, using the palette in `nes_palette_pkg` to turn NES colors into VGA colors
- `vga_sync`: VGA driver adapted from the course labs
- `ppu_top`: connects the PPU parts and gives them one external interface

### Controller

The keypad stands in for a standard NES controller. `hexpad_controller.vhd` scans the keypad, and `nes_controller.vhd` makes it look like the NES controller's shift register at `$4016`.

![](images/nes_controller.png "NES controller")

| Controller bit | NES button | Keypad key |
|---|---|---|
| 0 | A | C |
| 1 | B | E |
| 2 | Select | A |
| 3 | Start | B |
| 4 | Up | 2 |
| 5 | Down | 5 |
| 6 | Left | 4 |
| 7 | Right | 6 |
| | Reset | D |

### Results

**Donkey Kong**

![](images/donkey_kong.jpg "Donkey Kong running on NExyS")

**Super Mario Bros., World 1-1**

![](images/smb_world_1-1.jpg "Super Mario Bros. running on NExyS")

**Tower of Cards, a custom generated game**

![](images/tower_of_cards_win.jpg "Tower of Cards win screen on NExyS")

## Vivado Setup and Build Instructions

1. Clone the repository.
2. We chose to not include a Vivado project file due to incompatible versions. In the Vivado version of your choice, create a new RTL project for the Nexys A7-100T (part `xc7a100tcsg324-1`).
3. Add every `.vhd` file in `NExyS.srcs/sources_1/new/` as a design source.
4. Add `NExyS.srcs/sources_1/ip/clk_wiz_0/clk_wiz_0.xci` and generate its output products.
5. Add `NExyS.srcs/constrs_1/new/nes_top.xdc` as the constraints file.
6. Optionally, add the files in `NExyS.srcs/sim_1/new/` as simulation sources.
7. Set `nes_top` as the top module.
8. Choose a game (see below), or keep the default in `nes_top.vhd`.
9. Run synthesis.
10. Run implementation.
11. Generate the bitstream.
12. Open the Hardware Manager and program the board.
13. Plug in the keypad and the monitor, and confirm the game appears.

To use a different game, convert its `.nes` file and point the generics at the output:

```sh
python3 tools/nes2hex.py "roms/Game.nes"
```

This writes `<name>_prg.hex` (and `<name>_chr.hex` if the game has CHR ROM) next to the ROM.

ROM files can be configured in the nes_top file's generics.

Only mapper 0 (NROM) games work, because there is no ROM bank switching.

## Nexys Board Inputs and Outputs

Inputs:

- `clk_in`: 100 MHz board clock, turned into 40 MHz by `clk_wiz_0`
- `cpu_resetn`: the red CPU_RESET button, which resets the whole system
- `row[4:1]`: keypad rows on header JA (pins 7-10, pulled up)

Outputs:

- `col[4:1]`: keypad columns on header JA (pins 1-4)
- `vga_red`, `vga_green`, `vga_blue`: 4 bits per channel to the VGA port
- `vga_hsync`, `vga_vsync`: VGA sync, 800x600 at 60 Hz

```vhdl
entity nes_top is
    generic (
        RAM_FILE        : string   := "";
        PRG_FILE        : string   := "../../../roms/donkey_kong_prg.hex";
        PRG_ADDR_WIDTH  : positive := 15;          -- 32 KB at $8000
        CHR_FILE        : string   := "../../../roms/donkey_kong_chr.hex";
        MIRROR_VERTICAL : boolean  := false
    );
    port (
        clk_in     : in  std_logic;
        cpu_resetn : in  std_logic;
        col        : out std_logic_vector(4 downto 1);
        row        : in  std_logic_vector(4 downto 1) := "1111";
        vga_red    : out std_logic_vector(3 downto 0);
        vga_green  : out std_logic_vector(3 downto 0);
        vga_blue   : out std_logic_vector(3 downto 0);
        vga_hsync  : out std_logic;
        vga_vsync  : out std_logic
    );
end nes_top;
```

Additionally, there is the option to preload CPU RAM with `RAM_FILE`. With `PRG_FILE => ""` the reset vector reads `$0000`, so the CPU runs whatever program is in RAM. Useful for testbench validation.

## Testing and Verification

Each major block has a testbench in `NExyS.srcs/sim_1/new/`. Most are self-checking and end with "ALL TESTS PASSED" or a failure count.

| Testbench | What it checks |
|---|---|
| `tb_cpu.vhd` | Runs a 2664-byte test program covering all 151 official opcodes, including the page-cross and zero-page-wrap cases, and checks the reset sequence, 247 result bytes and instruction cycle counts |
| `tb_ppu_regs.vhd` | PPU register read-back behavior and status flags through `$2000-$2007` |
| `tb_ppu.vhd` | Renders a test scene (scrolling, flipped sprites, sprite priority, the 8-sprite limit), checks all 61,440 pixels of each frame, and writes each frame to a `.ppm` image |
| `tb_oam_dma.vhd` | OAM DMA contents and its 513/514-cycle CPU stall on both cycle parities |
| `tb_nes.vhd` | The whole system, running a small program from CPU RAM that writes palette and VRAM data through the PPU |

After simulation passed, we tested on the board with Super Mario Bros., Donkey Kong and Tower of Cards. `tools/nesemu.py` let us run Tower of Cards and take screenshots on a PC before building a bitstream.

## Team Contributions

| Team Member | Contributions |
|---|---|
| Stylianos Angelidis | CPU: ALU, `cpu_top`, all addressing modes, jumps, branches, stack, JSR/RTS, BRK/RTI, NMI, IRQ, `bit_latch`, CPU timing |
| Jack Gonser | RAM, `byte_register`, instruction decode state machine, zero page and absolute addressing, PPU, clock wizard, ROMs, tools |
| Kileen McNeill | NES controller, keypad controller, APU |

## Project Timeline

| Date/Week | Work Completed |
|---|---|
| 1| Project setup, notes on the NES architecture, Vivado project, 8-bit register |
| 2 | RAM, first version of the ALU |
| 3 | Top-level files, instruction decode state machine, controller RTL, immediate, implied, zero page and absolute addressing |
| 4 | PPU, jumps, branches, stack and subroutine instructions |
| 5 | Clock wizard, NMI, IRQ, indirect indexed addressing, cycle-accurate CPU timing, keypad, controller and APU modules, ROMs, Tower of Cards |

## Difficulties and Solutions

Timing was a difficult component. Ensuring the CPU & PPU are both in sync and cycle accurate is important to ensuring games run at the expected speed. If the clocks are too fast, a game would be impossible to play as it updates too quickly. 

Since the CPU can access PPU memory over `$2007`, care must be made to ensure the CPU & PPU don't collide on the bus. CPU accesses only use the memory bus on clocks when the renderer is not fetching, to ensure no collision.

The FPGA has no cartridge slot. Games are converted to hex files and loaded into block RAM when the design is synthesized, so changing games means building again. We built off the communitity standard `.nes` format, since many ROMs are already availble.

## Final Summary

NExyS is a functional NES emulator that full models the 6502 CPU & NES's PPU unit. It is cycle accurate, and can play any NES ROM that doesn't require banking support. ROMs are loaded at sythesis & deployed with a bitstream. There are plenty of oppertunities for improvement, including adding APU support (audio), controller 2, & ROM banking.