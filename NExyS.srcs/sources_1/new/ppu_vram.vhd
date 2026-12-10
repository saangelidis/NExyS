----------------------------------------------------------------------------------
-- PPU address space ($0000-$3EFF), U4 in the README
--   $0000-$1FFF  pattern tables -> 8 KB CHR RAM (stands in for cartridge CHR)
--   $2000-$3EFF  nametables     -> 2 KB CIRAM (ram.vhd), $3000+ mirrors $2000+
-- The cartridge picks which address line drives CIRAM A10:
--   MIRROR_VERTICAL = true  : A10 (side-by-side nametables, horizontal scrolling)
--   MIRROR_VERTICAL = false : A11 (stacked nametables, vertical scrolling)
-- Both memories are ram.vhd instances; read data comes out one clock after the address.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity ppu_vram is
    generic (
        MIRROR_VERTICAL : boolean := true;
        CHR_FILE        : string  := ""            -- optional CHR preload (see ram.vhd)
    );
    port (
        clk   : in  std_logic;
        addr  : in  std_logic_vector(13 downto 0);
        wdata : in  std_logic_vector(7 downto 0);
        we    : in  std_logic;
        rdata : out std_logic_vector(7 downto 0)
    );
end ppu_vram;

architecture Behavioral of ppu_vram is
    signal chr_cs, nt_cs : std_logic;
    signal ciram_a10 : std_logic;
    signal ciram_addr : std_logic_vector(10 downto 0);
    signal chr_q, nt_q : std_logic_vector(7 downto 0);
    signal rd_nt : std_logic := '0';
begin
    chr_cs    <= not addr(13);
    nt_cs     <= addr(13);
    ciram_a10 <= addr(10) when MIRROR_VERTICAL else addr(11);
    ciram_addr <= ciram_a10 & addr(9 downto 0);

    chr : entity work.ram
    generic map (ADDR_WIDTH => 13, INIT_FILE => CHR_FILE)
    port map (
        clk      => clk,
        cs       => chr_cs,
        we       => we,
        address  => addr(12 downto 0),
        data_in  => wdata,
        data_out => chr_q
    );

    ciram : entity work.ram
    generic map (ADDR_WIDTH => 11)
    port map (
        clk      => clk,
        cs       => nt_cs,
        we       => we,
        address  => ciram_addr,
        data_in  => wdata,
        data_out => nt_q
    );

    process (clk)
    begin
        if rising_edge(clk) then
            rd_nt <= addr(13);
        end if;
    end process;

    rdata <= nt_q when rd_nt = '1' else chr_q;
end Behavioral;
