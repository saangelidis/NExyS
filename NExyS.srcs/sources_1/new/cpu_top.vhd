library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.all;
use work.decode_pkg.all;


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
    -----------------
    signal ALUControl_Wire : std_logic_vector(2 downto 0); 
    signal ALU_A : std_logic_vector(7 downto 0);
    
    signal ALU_B : std_logic_vector(7 downto 0);
    signal tempALU_B : std_logic_vector(7 downto 0);
    signal carry_select : carry_sel_t;
    signal carry_in_ALU : std_logic;
    signal invert_B : std_logic;
    signal ALUOutput : std_logic_vector(7 downto 0);
    signal data_opcode : std_logic_vector(7 downto 0);
    
    signal stackAddress : std_logic_vector(7 downto 0);
    signal instruction : std_logic_vector(15 downto 0);
    
    signal CU_NZ : std_logic;    
    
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
    ALU_Control => ALUControl_Wire,      
    carry_in  => carry_in_ALU,                  
    register_1  => ALU_A,  
    register_2  => ALU_B,  
    register_out => ALUOutput,       
    overflow => ALUFlags(6),         
    carry_out => ALUFlags(0)
    );
   
    ControlUnit : entity work.instruction_decode
    port map(
    opcode       => data_opcode,
    -- sequencing --
    op_type      : out op_type_t;
    addr_mode    : out addr_mode_t;
    -- datapath --
    ALU_Control => ALUControlWire,
    src_a       => ALU_A,                 -- drives ALU register_1
    src_b       => tempALU_B,                 -- drives ALU register_2
    invert_b    => invert_B,              -- complement src_b before the ALU
    carry_sel    : out carry_sel_t;
    dest         : out data_sel_t;
    -- status register --
    update_nz   => ,                     -- N and Z from the result
    update_c    => ALUFlags(0),                     -- C from ALU carry_out
    update_v    => ALUFlags(6),                     -- V from ALU overflow
    bit_test    => ALUFlags(1),                     -- BIT: Z from the result, N/V from operand bits 7/6
    flag_sel     : out flag_sel_t;                    -- flag for OP_BRANCH / OP_FLAG
    flag_value   : out std_logic
    );
    
process (invert_B, tempALU_B)
begin    
    if invert_B = '1' then
    -- invert b
        ALU_B <= std_logic_vector(unsigned(not tempALU_B) + 1);    
    else 
    -- regular b
        ALU_B <= tempALU_B;
    end if;
end process;

process (carry_select, ALUFlags)
begin
   if carry_select = CARRY_ONE then 
        carry_in_ALU <= '1'; 
   elsif carry_select = CARRY_ZERO then
        carry_in_ALU <= '0';
   else
        carry_in_ALU <= ALUFlags(0);
   end if;
end process;

end Behavioral;
