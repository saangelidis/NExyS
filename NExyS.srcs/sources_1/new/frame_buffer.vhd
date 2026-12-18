-- Hold a frame in memory for the VGA driver
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity frame_buffer is
    port (
        clk   : in  std_logic;
        we    : in  std_logic;
        waddr : in  std_logic_vector(15 downto 0);
        wdata : in  std_logic_vector(5 downto 0);
        raddr : in  std_logic_vector(15 downto 0);
        rdata : out std_logic_vector(5 downto 0)
    );
end frame_buffer;

architecture Behavioral of frame_buffer is
    type fb_t is array (0 to 65535) of std_logic_vector(5 downto 0);
    signal fb : fb_t := (others => (others => '0'));
    attribute ram_style : string;
    attribute ram_style of fb : signal is "block";
begin
    process (clk)
    begin
        if rising_edge(clk) then
            if we = '1' then
                fb(to_integer(unsigned(waddr))) <= wdata;
            end if;
            rdata <= fb(to_integer(unsigned(raddr)));
        end if;
    end process;
end Behavioral;
