----------------------------------------------------------------------------------
-- Takes the place of ball.vhd from the VGA example: turns vga_sync's pixel
-- row/col into a frame buffer read and colours the pixel.
-- The 256x240 NES picture is doubled to 512x480 and centred in 800x600;
-- the border is black.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.nes_palette_pkg.all;

entity nes_video is
    port (
        clk       : in  std_logic;
        pixel_row : in  std_logic_vector(10 downto 0);
        pixel_col : in  std_logic_vector(10 downto 0);
        fb_addr   : out std_logic_vector(15 downto 0);
        fb_data   : in  std_logic_vector(5 downto 0);
        red       : out std_logic_vector(3 downto 0);
        green     : out std_logic_vector(3 downto 0);
        blue      : out std_logic_vector(3 downto 0)
    );
end nes_video;

architecture Behavioral of nes_video is
    constant X0 : integer := (800 - 512) / 2;   -- 144
    constant Y0 : integer := (600 - 480) / 2;   -- 60
    signal col, row : integer range 0 to 2047;
    signal xs, ys : unsigned(10 downto 0);
    signal in_win, in_win_d : std_logic := '0';
    signal rgb : std_logic_vector(11 downto 0);
begin
    col <= to_integer(unsigned(pixel_col));
    row <= to_integer(unsigned(pixel_row));
    in_win <= '1' when col >= X0 and col < X0 + 512 and row >= Y0 and row < Y0 + 480 else '0';

    xs <= unsigned(pixel_col) - X0;
    ys <= unsigned(pixel_row) - Y0;
    fb_addr <= std_logic_vector(ys(8 downto 1)) & std_logic_vector(xs(8 downto 1));

    -- the frame buffer answers one clock later, so delay the window flag to match
    process (clk)
    begin
        if rising_edge(clk) then
            in_win_d <= in_win;
        end if;
    end process;

    rgb   <= NES_PALETTE(to_integer(unsigned(fb_data))) when in_win_d = '1' else x"000";
    red   <= rgb(11 downto 8);
    green <= rgb(7 downto 4);
    blue  <= rgb(3 downto 0);
end Behavioral;
