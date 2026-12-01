library IEEE;
use IEEE.STD_LOGIC_1164.ALL;


entity cpu_top is
    Port ( 
        reset      : in std_logic;
        data_rw    : in std_logic;                      -- low : "write" || high : "read"
        data_in    : in std_logic_vector(7 DOWNTO 0);
        data_out   : out std_logic_vector(7 DOWNTO 0);
        address_out: in std_logic_vector(15 DOWNTO 0);
        INP        : out std_logic
        
    );
end cpu_top;

architecture Behavioral of cpu_top is

    
    
    begin
    

end Behavioral;
