-- RAM/ROM or whatever you need
-- Just an array
-- Implemented generically, so the synthesizer/implementer should hopefully shove it in the right BRAM intrinsic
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

    -- Loads values into RAM/ROM from hex dump
    -- Is synthesizable since the memory array is assigned this at initalization, so Vivado runs this at synthesis to preload the value
    -- Has to be impure since it relys on the VHDL file I/O library
    -- Feels kinda wrong to be outside of a testbench - but it does work sooo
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
