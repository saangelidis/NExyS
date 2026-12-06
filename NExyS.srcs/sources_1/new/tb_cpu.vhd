----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 12/01/2026 01:14:15 PM
-- Design Name: 
-- Module Name: NExyS_top - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: 
-- 
-- Dependencies: 
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
-- 
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use work.decode_pkg.all;

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity testbench is

end testbench;

architecture Behavioral of NExyS_top is    
    signal clk : std_logic := '0';
    signal reset   : std_logic;
    signal data_in, data_out : std_logic_vector(7 downto 0);
    signal data_we : std_logic;
    signal address : std_logic_vector(15 downto 0);
    signal INP     : std_logic;

    type mem_t is array (0 to 65535) of std_logic_vector(7 downto 0);
    signal mem : mem_t := (
        0 => x"A9", 1 => x"05",    -- LDA #$05
        2 => x"AA",                -- TAX
        3 => x"E8",                -- INX
        4 => x"18",                -- CLC
        5 => x"69", 6 => x"10",    -- ADC #$10
        7 => x"C9", 8 => x"15",    -- CMP #$15
        others => x"00"            -- $00 = BRK, which the FSM can't do yet, so it halts
    );
        
    begin
          uut : entity work.cpu_top        -- "unit under test"
    port map (
        clk         => clk,
        reset       => reset,
        data_in     => data_in,
        data_out    => data_out,
        data_we     => data_we,
        address_bus => address,
        INP         => INP
    );

    clk   <= not clk after 5 ns;         -- 10 ns period = 100 MHz
    reset <= '1', '0' after 20 ns;       -- hold reset for two clock edges, then let go
    
    -- memory read: answers straight away
    data_in <= mem(to_integer(unsigned(address)));

    -- memory write: on the clock edge, when the CPU says so
    mem_write : process (clk)
    begin
        if rising_edge(clk) then
            if data_we = '1' then
                mem(to_integer(unsigned(address))) <= data_out;
            end if;
        end if;
    end process;
    
end Behavioral;
