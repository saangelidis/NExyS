----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 12/03/2026 01:22:13 PM
-- Design Name: 
-- Module Name: controller - Behavioral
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

entity controller is
--  Port ( );
    port (
        a_pressed : out std_logic;
        b_pressed : out std_logic;
        select_pressed : out std_logic;
        start_pressed : out std_logic;
        up_pressed : out std_logic;
        left_pressed : out std_logic;
        down_pressed : out std_logic;
        right_pressed : out std_logic;
        reset_pressed : out std_logic       
    );
end controller;

architecture Behavioral of controller is

begin


end Behavioral;
