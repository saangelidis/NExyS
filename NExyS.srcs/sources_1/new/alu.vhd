----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 11/24/2026 01:13:23 PM
-- Design Name: 
-- Module Name: alu - Behavioral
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
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity alu is
--  Port ( );
port(
    ALU_Control        : in  std_logic_vector(2 DOWNTO 0); -- selects operation
    carry_in           : in  std_logic;                    
    register_1         : in  std_logic_vector(7 downto 0); 
    register_2         : in  std_logic_vector(7 downto 0); 
    register_out       : out std_logic_vector(7 downto 0); 
    -- flags --
    overflow           : out std_logic;
    carry_out          : out std_logic
);
end alu;

architecture Behavioral of alu is
    begin
    calculation : process (ALU_Control, register_1, register_2, carry_in)
        variable sum : unsigned(8 downto 0);
    begin
        -- defaults: every output has a value on every path
        register_out <= (others => '0');
        carry_out    <= '0';
        overflow     <= '0';

        case ALU_Control is
            when "000" => -- SUM
                sum := unsigned('0' & register_1) + unsigned('0' & register_2);
                if carry_in = '1' then
                    sum := sum + 1;
                end if;
                register_out <= std_logic_vector(sum(7 downto 0));
                carry_out    <= sum(8);
                overflow     <= (register_1(7) xnor register_2(7)) and (register_1(7) xor sum(7));
            
            when "001" => -- AND
                register_out <= register_1 and register_2;
            when "010" => -- OR
                register_out <= register_1 or register_2;
            when "011" => -- XOR
                register_out <= register_1 xor register_2;
            when "100" => -- SHIFT RIGHT
                register_out <= carry_in & register_1(7 downto 1);
                carry_out    <= register_1(0);
            when others =>
                null;
        end case;
    end process;


end Behavioral;
