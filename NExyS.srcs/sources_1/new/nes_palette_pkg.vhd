----------------------------------------------------------------------------------
-- NES colour index ($00-$3F) to 12-bit RGB (4 bits per channel, Nexys A7 VGA).
-- A common 2C02 palette, rounded to 4 bits.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

package nes_palette_pkg is
    type nes_palette_t is array (0 to 63) of std_logic_vector(11 downto 0);  -- RRRR GGGG BBBB
    constant NES_PALETTE : nes_palette_t := (
        x"777", x"00F", x"00B", x"42B", x"908", x"A02", x"A10", x"810",  -- $00-$07
        x"530", x"070", x"060", x"050", x"045", x"000", x"000", x"000",  -- $08-$0F
        x"BBB", x"07F", x"05F", x"64F", x"D0C", x"D05", x"F30", x"D51",  -- $10-$17
        x"A70", x"0B0", x"0A0", x"0A4", x"088", x"000", x"000", x"000",  -- $18-$1F
        x"FFF", x"4BF", x"68F", x"97F", x"F7F", x"F59", x"F75", x"F94",  -- $20-$27
        x"FB0", x"BF1", x"5D5", x"5F9", x"0ED", x"777", x"000", x"000",  -- $28-$2F
        x"FFF", x"ADF", x"BBF", x"DBF", x"FBF", x"FAB", x"ECA", x"FDA",  -- $30-$37
        x"FD7", x"DF7", x"BFB", x"BFD", x"0FF", x"FDF", x"000", x"000"   -- $38-$3F
    );
end package;
