----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 12/10/2026 01:06:53 PM
-- Design Name: 
-- Module Name: hexpad_controller - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: translates physical keypad presses into 8 NES button signals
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

ENTITY hexpad_controller IS
	PORT (
		samp_ck : IN STD_LOGIC; -- clock to strobe columns
		col : OUT STD_LOGIC_VECTOR (4 DOWNTO 1); -- output column lines
		row : IN STD_LOGIC_VECTOR (4 DOWNTO 1); -- input row lines
		nes_buttons : OUT STD_LOGIC_VECTOR (7 DOWNTO 0); -- hex value of key depressed
	    reset_key : OUT STD_LOGIC); -- indicates when a key has been pressed
END hexpad_controller;

ARCHITECTURE Behavioral OF hexpad_controller IS
	SIGNAL CV1, CV2, CV3, CV4 : std_logic_vector (4 DOWNTO 1) := "1111"; -- column vector of each row
	SIGNAL curr_col : std_logic_vector (4 DOWNTO 1) := "1110"; -- current column code
BEGIN
	-- This process synchronously tests the state of the keypad buttons. On each edge of samp_ck,
	-- this module outputs a column code to the keypad in which one column line is held low while the
	-- other three column lines are held high. The row outputs of that column are then read
	-- into the corresponding column vector. The current column is then updated ready for the next
	-- clock edge. Remember that curr_col is not updated until the process suspends.
	strobe_proc : PROCESS
	BEGIN
		WAIT UNTIL rising_edge(samp_ck);
		CASE curr_col IS
			WHEN "1110" => 
				CV1 <= row;
				curr_col <= "1101";
			WHEN "1101" => 
				CV2 <= row;
				curr_col <= "1011";
			WHEN "1011" => 
				CV3 <= row;
				curr_col <= "0111";
			WHEN "0111" => 
				CV4 <= row;
				curr_col <= "1110";
			WHEN OTHERS => 
				curr_col <= "1110";
		END CASE;
	END PROCESS;
	-- This process runs whenever any of the column vectors change. Each vector is tested to see
	-- if there are any '0's in the vector. This would indicate that a button had been pushed in
	-- that column. If so, the value of the button is output and the hit signal is assereted. If
	-- not button is pushed, the hit signal is cleared
	out_proc : PROCESS (CV1, CV2, CV3, CV4)
	BEGIN
		nes_buttons(0) <= not CV4(3); --A (C)
		nes_buttons(1) <= not CV3(4); --B (E)
		nes_buttons(2) <= not CV4(1); --Select (A)
		nes_buttons(3) <= not CV4(2); --Start (B)
		nes_buttons(4) <= not CV2(1); --Up (2)
		nes_buttons(5) <= not CV2(2); --Down (5)
		nes_buttons(6) <= not CV1(2); --Left (4)
		nes_buttons(7) <= not CV3(2); --Right (6)
		reset_key <= not CV4(4); --(D)
	END PROCESS;
	col <= curr_col;
END Behavioral;