----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 12/10/2026 01:06:53 PM
-- Design Name: 
-- Module Name: nes_controller - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: takes 8 button signals & implements the NES controller's
--              serial communication protocol so the NES CPU can read the buttons
-- 
-- Dependencies: 
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
-- 
----------------------------------------------------------------------------------

LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;

entity nes_controller is
    port (
        clk : in std_logic; --main FPGA clock
        nes_buttons : in std_logic_vector(7 downto 0); --8 keypad buttons
        
        --signals from CPU memory-mapped I/O
        strobe : in std_logic;
        read_enable : in std_logic;
        
        serial_data : out std_logic  --serial response to CPU
    );
end nes_controller;

ARCHITECTURE Behavioral OF nes_controller IS
    signal shift_reg : std_logic_vector(7 downto 0);
    signal bit_count : integer range 0 to 8 := 0;
BEGIN
    controller_proc : process(clk)
    begin
        if rising_edge(clk) then
            
            -- while strobe is high, continuously capture buttons
            if strobe = '1' then
                shift_reg <= nes_buttons;
                bit_count <= 0;
            
            -- when CPU reads, advance to next button
            elsif read_enable = '1' then
                if bit_count < 8 then
                    shift_reg <= '0' & shift_reg(7 downto 1);
                    bit_count <= bit_count + 1;
                end if;   
            end if;
        end if;
    end process;
    
    -- serial output to CPU
    serial_data <= nes_buttons(0) when strobe = '1'
        else shift_reg(0) when bit_count < 8
        else '1';
        
END Behavioral;