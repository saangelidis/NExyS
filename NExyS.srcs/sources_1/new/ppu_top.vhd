----------------------------------------------------------------------------------
-- PPU side of the NES: everything between the CPU's view of $2000-$2007 and
-- the VGA connector.
--
--   CPU regs --> ppu (U5) --> frame_buffer --> nes_video + vga_sync --> VGA
--                  |
--               ppu_vram: CHR 8 KB + CIRAM 2 KB (U4)
--
-- The PPU renders 256x240 into the frame buffer at the NES dot rate; the VGA
-- side scans it out doubled to 512x480, centred in 800x600 (the vgaball setup).
-- CHR is RAM, so a program uploads its tiles through $2006/$2007, or give
-- CHR_FILE (hex bytes, one per line, see ram.vhd) to preload it like CHR ROM.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity ppu_top is
    generic (
        MIRROR_VERTICAL : boolean := true;
        CHR_FILE        : string  := ""
    );
    port (
        clk         : in  std_logic;                      -- 40 MHz pixel clock
        reset       : in  std_logic;
        dot_ce      : in  std_logic;                      -- from ppu_clkgen
        dot_ce_next : in  std_logic;
        -- CPU side (from address_decoder)
        reg_cs      : in  std_logic;
        reg_rw      : in  std_logic;
        reg_addr    : in  std_logic_vector(2 downto 0);
        reg_din     : in  std_logic_vector(7 downto 0);
        reg_dout    : out std_logic_vector(7 downto 0);
        nmi_n       : out std_logic;
        -- VGA connector
        vga_red     : out std_logic_vector(3 downto 0);
        vga_green   : out std_logic_vector(3 downto 0);
        vga_blue    : out std_logic_vector(3 downto 0);
        vga_hsync   : out std_logic;
        vga_vsync   : out std_logic
    );
end ppu_top;

architecture Behavioral of ppu_top is
    signal vram_addr : std_logic_vector(13 downto 0);
    signal vram_rdata, vram_wdata : std_logic_vector(7 downto 0);
    signal vram_we : std_logic;

    signal pix_we : std_logic;
    signal pix_x, pix_y : std_logic_vector(7 downto 0);
    signal pix_color, fb_data : std_logic_vector(5 downto 0);
    signal fb_addr, fb_waddr : std_logic_vector(15 downto 0);

    signal S_red, S_green, S_blue : std_logic_vector(3 downto 0);
    signal S_pixel_row, S_pixel_col : std_logic_vector(10 downto 0);
begin

    ppu0 : entity work.ppu
    port map (
        clk         => clk,
        reset       => reset,
        dot_ce      => dot_ce,
        dot_ce_next => dot_ce_next,
        reg_cs      => reg_cs,
        reg_rw      => reg_rw,
        reg_addr    => reg_addr,
        reg_din     => reg_din,
        reg_dout    => reg_dout,
        nmi_n       => nmi_n,
        vram_addr   => vram_addr,
        vram_rdata  => vram_rdata,
        vram_wdata  => vram_wdata,
        vram_we     => vram_we,
        pix_we      => pix_we,
        pix_x       => pix_x,
        pix_y       => pix_y,
        pix_color   => pix_color
    );

    vram : entity work.ppu_vram
    generic map (MIRROR_VERTICAL => MIRROR_VERTICAL, CHR_FILE => CHR_FILE)
    port map (
        clk   => clk,
        addr  => vram_addr,
        wdata => vram_wdata,
        we    => vram_we,
        rdata => vram_rdata
    );

    fb_waddr <= pix_y & pix_x;

    fb : entity work.frame_buffer
    port map (
        clk   => clk,
        we    => pix_we,
        waddr => fb_waddr,
        wdata => pix_color,
        raddr => fb_addr,
        rdata => fb_data
    );

    video : entity work.nes_video
    port map (
        clk       => clk,
        pixel_row => S_pixel_row,
        pixel_col => S_pixel_col,
        fb_addr   => fb_addr,
        fb_data   => fb_data,
        red       => S_red,
        green     => S_green,
        blue      => S_blue
    );

    vga_driver : entity work.vga_sync
    port map (
        pixel_clk => clk,
        red_in    => S_red,
        green_in  => S_green,
        blue_in   => S_blue,
        red_out   => vga_red,
        green_out => vga_green,
        blue_out  => vga_blue,
        hsync     => vga_hsync,
        vsync     => vga_vsync,
        pixel_row => S_pixel_row,
        pixel_col => S_pixel_col
    );

end Behavioral;
