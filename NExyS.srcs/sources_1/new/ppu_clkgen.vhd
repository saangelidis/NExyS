-- Generate the ratio between the PPU & CPU given a 40MHz input clk
-- 3 PPU cycles per 1 CPU cycle
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity ppu_clkgen is
    generic (
        DOT_INC : natural := 89342;
        DOT_MOD : natural := 663168
    );
    port (
        clk         : in  std_logic;
        reset       : in  std_logic;
        dot_ce      : out std_logic;
        dot_ce_next : out std_logic;
        cpu_ce      : out std_logic
    );
end ppu_clkgen;

architecture Behavioral of ppu_clkgen is
    signal acc  : natural range 0 to DOT_MOD - 1 := 0;
    signal div3 : natural range 0 to 2 := 0;
    signal next_i : std_logic;
begin
    next_i      <= '1' when acc + DOT_INC >= DOT_MOD else '0';
    dot_ce_next <= next_i; -- dot_ce ensures the CPU can't access VRAM while the PPU is drawing. When dot_ce is active, the PPU hides VRAM to process.

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                acc    <= 0;
                div3   <= 0;
                dot_ce <= '0';
                cpu_ce <= '0';
            else
                cpu_ce <= '0';
                if next_i = '1' then
                    acc <= acc + DOT_INC - DOT_MOD;
                    if div3 = 2 then
                        div3   <= 0;
                        cpu_ce <= '1';
                    else
                        div3 <= div3 + 1;
                    end if;
                else
                    acc <= acc + DOT_INC;
                end if;
                dot_ce <= next_i;
            end if;
        end if;
    end process;
end Behavioral;
