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

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity NExyS_top is
    port ( 
        clk : in std_logic
    
    
    );
end NExyS_top;

architecture Behavioral of NExyS_top is
    begin

    A : entity work.byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    X : byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    Y : byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    SP : byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    P : byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    
    
end Behavioral;
