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
        clk : in std_logic;
        
        -- PmodKYPD connections
        col : out std_logic_vector(4 downto 1);
        row : in std_logic_vector(4 downto 1)
    
    
    );
end NExyS_top;

architecture Behavioral of NExyS_top is
  
    signal samp_ck : std_logic := '0';
    signal counter : integer range 0 to 49999 := 0;
    
    signal nes_buttons : std_logic_vector(7 downto 0);
    signal reset_key : std_logic;
    
    begin
    --Instantiate keypad controller
    hexpad_inst : entity work.hexpad_controller
        port map (
            samp_ck => samp_ck,
            col => col,
            row => row,
            nes_buttons => nes_buttons,
            reset_key => reset_key
        );
        
    clock_divider : process(clk)
    begin
        if rising_edge(clk) then
            if counter = 49999 then
                counter <= 0;
                samp_ck <= not samp_ck;
            else
                counter <= counter + 1;
            end if;
        end if;
    end process;    
    
end Behavioral;
