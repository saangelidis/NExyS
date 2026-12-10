----------------------------------------------------------------------------------
-- Generic synchronous RAM / ROM
--
-- One instance per memory in the system:
--   CPU RAM (U1)      ADDR_WIDTH => 11   2 KB
--   CIRAM / VRAM (U4) ADDR_WIDTH => 11   2 KB nametables
--   CHR (cartridge)   ADDR_WIDTH => 13   8 KB pattern tables
--   PRG (cartridge)   ADDR_WIDTH => 15   32 KB, we => '0', INIT_FILE => program
--
-- Timing: address is sampled on the rising edge while cs = '1'; data_out is
-- valid after that edge (one clock of read latency) and holds while cs = '0'.
-- A write (cs and we) also returns the old contents on data_out (read-first).
--
-- INIT_FILE: optional text file, one hex byte per line ("A9", "05", ...),
-- loaded from address 0 up. Lines past the end of the file stay 0. The same
-- file works in Vivado synthesis, xsim and GHDL. Leave it "" for a blank RAM.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use IEEE.STD_LOGIC_TEXTIO.ALL;
use STD.TEXTIO.ALL;

entity ram is
    generic (
        ADDR_WIDTH : positive := 11;
        DATA_WIDTH : positive := 8;
        INIT_FILE  : string   := ""
    );
    port (
        clk      : in  std_logic;
        cs       : in  std_logic;
        we       : in  std_logic;
        address  : in  std_logic_vector(ADDR_WIDTH - 1 downto 0);
        data_in  : in  std_logic_vector(DATA_WIDTH - 1 downto 0);
        data_out : out std_logic_vector(DATA_WIDTH - 1 downto 0)
    );
end ram;

architecture Behavioral of ram is
    type mem_t is array (0 to 2 ** ADDR_WIDTH - 1) of std_logic_vector(DATA_WIDTH - 1 downto 0);

    impure function load_init return mem_t is
        file f : text;
        variable l : line;
        variable value : std_logic_vector(DATA_WIDTH - 1 downto 0);
        variable m : mem_t := (others => (others => '0'));
        variable i : natural := 0;
    begin
        if INIT_FILE /= "" then
            file_open(f, INIT_FILE, read_mode);
            while not endfile(f) and i < m'length loop
                readline(f, l);
                if l'length > 0 then
                    hread(l, value);
                    m(i) := value;
                    i := i + 1;
                end if;
            end loop;
            file_close(f);
        end if;
        return m;
    end function;

    signal mem : mem_t := load_init;
begin

    process (clk)
    begin
        if rising_edge(clk) then
            if cs = '1' then
                if we = '1' then
                    mem(to_integer(unsigned(address))) <= data_in;
                end if;
                data_out <= mem(to_integer(unsigned(address)));
            end if;
        end if;
    end process;

end Behavioral;
