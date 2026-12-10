# NExyS
**NES implementation in VHDL**

General reference:

U1 - Main RAM / CPU RAM
U2 - Buffer to fix problem with cartridge 10 bit video rom address bus and PPU's ability to write in 8 bits
U3 - CPU memory map De-Mux (what is cpu talking to currently)
U4 - PPU RAM
U5 - PPU
U6 - CPU
U7 - Buffer for controllers

P1 - cartridge
P2 - expansion port
P3 - video port
P4 & P5 - controller ports

## System (`nes_top.vhd`)

```
clk_in 100 MHz -> clk_40mhz -> everything on the 40 MHz VGA pixel clock
ppu_clkgen: dot_ce (~5.39 MHz) and cpu_ce (every 3rd dot, ~1.8 MHz)

cpu_top (U6) --- address_decoder (U3) ---+--- ram, 2 KB          (U1)  $0000-$1FFF
     ^                                   +--- ppu_top            (U5)  $2000-$3FFF
     |                                   +--- OAM DMA / pads     (U7)  $4014, $4016/7
     +---- nmi_n --- ppu_top             +--- ram as PRG ROM     (P1)  $8000-$FFFF
```

Bus timing (details in `address_decoder.vhd`): the CPU does one bus cycle per
`master_ce` pulse (`cpu_ce`, held off during OAM DMA). It sets address /
data_out / data_we after one pulse, and the next pulse ends the cycle: reads
are sampled and writes happen then. `cpu_top`'s `ce` port defaults to `'1'`,
so `tb_cpu` runs exactly as before.

`ram.vhd` is generic (`ADDR_WIDTH`, `DATA_WIDTH`, `INIT_FILE`) and is used for
CPU RAM, PRG ROM, CHR and the nametable RAM. `INIT_FILE` is one hex byte per line.

Until `cpu_top` fetches the reset vector it starts at $0000, which is RAM, so
`nes_top`'s `RAM_FILE` generic can preload a program there.

Still to do on the CPU side: reset vector, NMI (the `nmi_n` port is there but
unused), branches, stack, JSR/RTS/RTI, indirect modes. `controller.vhd` needs
a serial interface (`joy_strobe` / `joyN_read` / `joyN_data` in `nes_top`).

## PPU (U5)

`ppu.vhd` is the 2C02: registers $2000-$2007, loopy scroll registers, the
background fetch/shift pipeline, sprite evaluation (8 per line, sprite 0 hit,
overflow), 8x8 and 8x16 sprites, palette RAM, OAM and NMI. `ppu_clkgen` times
it so one NES frame lasts exactly one 800x600 VGA frame.

| file | what |
|---|---|
| `ppu.vhd` | PPU core |
| `ppu_top.vhd` | PPU + VRAM + frame buffer + VGA out |
| `ppu_clkgen.vhd` | dot / CPU clock enables |
| `ppu_vram.vhd` | PPU bus: 8 KB CHR RAM + 2 KB CIRAM with mirroring (both `ram.vhd`) |
| `frame_buffer.vhd`, `nes_video.vhd`, `nes_palette_pkg.vhd`, `vga_sync.vhd` | 256x240 frame buffer, doubled and centred on 800x600 VGA |
| `address_decoder.vhd` | CPU memory map, bus mux, controller ports |
| `oam_dma.vhd` | $4014 OAM DMA, cycle-accurate 513/514-cycle CPU halt |
| `clk_40mhz.vhd`, `nes_top.vhd`, `constrs_1/new/nes_top.xdc` | Nexys A7 project top |
| `tb_ppu.vhd` | loads a test scene, writes each frame to `frame_<n>.ppm` |
| `tb_ppu_regs.vhd` | self-checking register / flag test |
| `tb_oam_dma.vhd` | self-checking DMA test: copied data and 513/514 cycle lengths |
| `tb_nes.vhd` + `tb_nes_program.hex` | whole system: a CPU program writes/reads the PPU, checks the VGA output |
