library IEEE;
use IEEE.STD_LOGIC_1164.ALL;


entity cpu_top is
    Port ( 
        reset      : in std_logic;
        data_rw    : in std_logic;                      -- low : "write" || high : "read"
        data_in    : in std_logic_vector(7 DOWNTO 0);
        data_out   : out std_logic_vector(7 DOWNTO 0);
        address_bus: inout std_logic_vector(15 DOWNTO 0);
        INP        : out std_logic
        
    );
end cpu_top;

architecture Behavioral of cpu_top is
    -- 7  bit  0 --
    -- NV(1B D)IZC --
    signal ALUFlags : std_logic_vector(7 downto 0);
    signal ALUOutput : std_logic_vector(7 downto 0);
    signal stackAddress : std_logic_vector(7 downto 0);
    signal instruction : std_logic_vector(15 downto 0);
    
    begin
    
    -- accumulator --
    A : entity work.byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    X : entity work.byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    Y : entity work.byte_register
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    SP : entity work.byte_register -- stack pointer
    port map (
        value_in => stackAddress,
        write_enable =>
        read_enable =>
        clk =>
        value_out =>
    );
    
    -- NV1B DIZC --
    -- N is negative
    -- V is overflow
    -- 1 is always 1
    -- B is switched depending on an interrupt rule that I don't understand -- https://www.nesdev.org/wiki/Status_flags
    -- D is 'decimal mode', which does not exist on NES
    -- I is interrupt disable
    -- Z is zero
    -- C is carry
    
    P : entity work.byte_register -- ALU FLAGS 
    port map (
        value_in => ALUFlags,
        write_enable => 
        read_enable =>
        clk =>
        value_out =>
    );
    PC : entity work.byte_register
    generic map(
        DATA_WIDTH => 16
    );
    port map (
        value_in => 
        write_enable =>
        read_enable =>
        clk => 
        value_out => instruction;
    );
    
    ALU : entity work.alu
    port map(
    ALU_Control =>       
    carry_in                               
    register_1          
    register_2          
    register_out => ALUOutput;       
    overflow => ALUFlags(6),         
    carry_out => ALUFlags(0)
    );
    
    
    address_bus <= instruction;
    
    
    

end Behavioral;
