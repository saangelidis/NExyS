----------------------------------------------------------------------------------
-- 100 MHz -> 40.1 MHz for 800x600@60 VGA (same MMCM settings as clk_wiz_0 in
-- the vgaball project: 100 * 10.125 / 25.25).
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
library UNISIM;
use UNISIM.VComponents.all;

entity clk_40mhz is
    port (
        clk_in  : in  std_logic;
        clk_out : out std_logic;
        locked  : out std_logic
    );
end clk_40mhz;

architecture Behavioral of clk_40mhz is
    signal clkfb, clkfb_buf, clk0 : std_logic;
begin
    mmcm : MMCME2_BASE
    generic map (
        BANDWIDTH        => "OPTIMIZED",
        CLKIN1_PERIOD    => 10.0,
        DIVCLK_DIVIDE    => 1,
        CLKFBOUT_MULT_F  => 10.125,
        CLKOUT0_DIVIDE_F => 25.25
    )
    port map (
        CLKIN1   => clk_in,
        CLKFBIN  => clkfb_buf,
        CLKFBOUT => clkfb,
        CLKOUT0  => clk0,
        LOCKED   => locked,
        PWRDWN   => '0',
        RST      => '0'
    );

    fb_buf  : BUFG port map (I => clkfb, O => clkfb_buf);
    out_buf : BUFG port map (I => clk0,  O => clk_out);
end Behavioral;
