----------------------------------------------------------------------------------
-- Company: 
-- Engineer: Stylianos Angelidis
-- 
-- Create Date: 12/13/2026 12:23:38 PM
-- Design Name: 
-- Module Name: bit_latch - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: 1 bit register to store NMI and RST flags more cleanly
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

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity bit_latch is

port(
      value_in     : in  std_logic;
      write_enable : in  std_logic;
      clk          : in  std_logic;
      value_out    : out std_logic
    );
end bit_latch;

architecture Behavioral of bit_latch is

signal value : std_logic;

begin
    process(clk)
    begin
        if rising_edge(clk) and write_enable = '1' then
            value <= value_in;
        end if;
    end process;
    value_out <= value;

end Behavioral;
