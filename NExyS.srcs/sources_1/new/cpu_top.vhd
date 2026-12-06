library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.all;
use work.decode_pkg.all;

entity cpu_top is
    Port (
        clk        : in std_logic;
        reset      : in std_logic;
        data_in    : in std_logic_vector(7 DOWNTO 0);
        data_out   : out std_logic_vector(7 DOWNTO 0);
        data_we    : out std_logic;                      
        address_bus: out std_logic_vector(15 DOWNTO 0);
        INP        : out std_logic 
    );
end cpu_top;

architecture Behavioral of cpu_top is
    
    signal op_type   : op_type_t;
    signal addr_mode : addr_mode_t;
    signal ALUControl_Wire : std_logic_vector(2 downto 0); 
    signal selectA, selectB, selectDest : data_sel_t;
    signal invert_B : std_logic;    
    signal carry_select : carry_sel_t;
    signal update_nz, update_c, update_v, bit_test : std_logic;
    
    -----------------
    signal carry_in_ALU : std_logic;    
    signal ALU_A, ALU_B, tempALU_B : std_logic_vector(7 downto 0);
    signal ALUOutput : std_logic_vector(7 downto 0);
    
    signal ALU_overflow, ALU_carry : std_logic;
   
    signal flag_select :  flag_sel_t;
    signal ALUFlagValue : std_logic;
      
    signal accumulator_in, accumulator_out : std_logic_vector(7 downto 0);
    signal Xreg_in, Xreg_out : std_logic_vector(7 downto 0);
    signal Yreg_in, Yreg_out : std_logic_vector(7 downto 0);
    signal ALUFlags : std_logic_vector(7 downto 0); -- NV(1B D)IZC -- P register
    signal SP_in, SP_out, IR_out : std_logic_vector(7 downto 0);
    signal PC_in, PC_out : std_logic_vector(15 downto 0);
    signal P_out : std_logic_vector(7 downto 0);
    signal A_we, X_we, Y_we, SP_we, P_we, IR_we, PC_we : std_logic;
    
    signal registers_we : std_logic;
    
    type addr_src_t is (ADDR_PC, ADDR_STACK);
    signal addr_sel : addr_src_t;
    signal PC_inc : std_logic;
    signal mem_we : std_logic;
    
    type state_t is (S_FETCH, S_EXECUTE, S_HALT);
    signal state, next_state : state_t;
    
   begin
    INP <= '0'; 
    -- accumulator --
    A : entity work.byte_register
    port map (
        value_in => accumulator_in,
        write_enable => A_we,
        clk => clk,
        value_out => accumulator_out
    );
    
    X : entity work.byte_register
    port map (
        value_in => Xreg_in,
        write_enable => X_we,
        clk => clk,
        value_out => Xreg_out
    );
    
    Y : entity work.byte_register
    port map (
        value_in => Yreg_in,
        write_enable => Y_we,
        clk => clk,
        value_out => Yreg_out
    );
    
    SP : entity work.byte_register -- stack pointer
    port map (
        value_in => SP_in,
        write_enable => SP_we,
        clk => clk,
        value_out => SP_out
    );

    P : entity work.byte_register -- ALU FLAGS      -- NV1B DIZC --
    port map (                                      -- N is negative
        value_in => ALUFlags,                       -- V is overflow
        write_enable => P_we,                       -- 1 is always 1
        clk => clk,                                 -- B is switched depending on an interrupt rule that I don't understand
        value_out => P_out                          -- D is 'decimal mode', which does not exist on NES
    );                                              -- I is interrupt disable
                                                    -- Z is zero
    IR : entity work.byte_register                  -- C is carry
    port map (
        value_in => data_in,
        write_enable => IR_we,
        clk => clk,
        value_out => IR_out
    );
    
    PC : entity work.byte_register
    generic map(
        DATA_WIDTH => 16
    )
    port map (
        value_in => PC_in,
        write_enable => PC_we,
        clk => clk,
        value_out => PC_out
    );
    
    ALU : entity work.alu
    port map(
    ALU_Control => ALUControl_Wire,      
    carry_in  => carry_in_ALU,                  
    register_1  => ALU_A,  
    register_2  => ALU_B,  
    register_out => ALUOutput,       
    overflow => ALU_overflow,         
    carry_out => ALU_carry
    );

accumulator_in <= ALUOutput;
Xreg_in        <= ALUOutput;
Yreg_in        <= ALUOutput;
SP_in          <= ALUOutput;


-- selecting which register to write to --
A_we  <= registers_we when selectDest = SEL_A  else '0';
X_we  <= registers_we when selectDest = SEL_X  else '0';
Y_we  <= registers_we when selectDest = SEL_Y  else '0';
SP_we <= registers_we when selectDest = SEL_SP else '0';
P_we  <= registers_we;   
 
-- clocking the Program Counter --
PC_in <= std_logic_vector(unsigned(PC_out) + 1);
PC_we <= PC_inc; 

    ControlUnit : entity work.instruction_decode
    port map(
    opcode       => IR_out,
    -- sequencing --
    op_type      => op_type,
    addr_mode    => addr_mode,
    -- datapath --
    ALU_Control => ALUControl_Wire,
    src_a       => selectA,                 -- drives ALU register_1
    src_b       => selectB,                 -- drives ALU register_2
    invert_b    => invert_B,              -- complement src_b before the ALU
    carry_sel   => carry_select,
    dest        => selectDest,
    -- status register --
    update_nz   => update_nz,                     -- N and Z from the result
    update_c    => update_c,                     -- C from ALU carry_out
    update_v    => update_v,                     -- V from ALU overflow
    bit_test    => bit_test,                     -- BIT: Z from the result, N/V from operand bits 7/6
    flag_sel    => flag_select,                    -- flag for OP_BRANCH / OP_FLAG
    flag_value  => ALUFlagValue
    );

with addr_sel select
    address_bus <= PC_out when ADDR_PC,
                   x"01" & SP_out when ADDR_STACK; -- 2 byte stack addresses are always 01XX in hex

-- clocking the data "bus"
data_out <= ALUOutput;
data_we <= mem_we;


process (selectA, accumulator_out, Xreg_out, Yreg_out, SP_out, P_out, data_in)
begin
    case selectA is
        when SEL_NONE => 
            ALU_A <= "00000000";
        when SEL_A => 
            ALU_A <= accumulator_out;
        when SEL_X =>
            ALU_A <= Xreg_out;
        when SEL_Y =>
            ALU_A <= Yreg_out;
        when SEL_SP => 
            ALU_A <= SP_out;
        when SEL_P => 
            ALU_A <= P_out or "00110000";
        when SEL_MEM =>
            ALU_A <= data_in;
    end case;
end process;

process (selectB, accumulator_out, Xreg_out, Yreg_out, SP_out, P_out, data_in)
begin
    case selectB is
        when SEL_NONE => 
            tempALU_B <= "00000000";
        when SEL_A => 
            tempALU_B <= accumulator_out;
        when SEL_X =>
            tempALU_B <= Xreg_out;
        when SEL_Y =>
            tempALU_B <= Yreg_out;
        when SEL_SP => 
            tempALU_B <= SP_out;
        when SEL_P => 
            tempALU_B <= P_out or "00110000";
        when SEL_MEM =>
            tempALU_B <= data_in;
    end case;
end process;

ALU_B <= not tempALU_B when invert_B = '1' else tempALU_B;

process (carry_select, P_out)
begin
   if carry_select = CARRY_ONE then 
        carry_in_ALU <= '1'; 
   elsif carry_select = CARRY_ZERO then
        carry_in_ALU <= '0';
   else
        carry_in_ALU <= P_out(0);
   end if;
end process;

flags_next : process (P_out, ALUOutput, tempALU_B, alu_carry, alu_overflow, update_nz, update_c, update_v, bit_test, op_type, flag_select, ALUFlagValue, selectDest)
    variable p : std_logic_vector(7 downto 0);

begin
    p := P_out;                                  -- start from the flags as they are now

    if selectDest = SEL_P then                   -- PLP / RTI: replace all flags
        p := ALUOutput;
    end if;

    if update_nz = '1' then                      -- N = bit 7 of the result
        p(7) := ALUOutput(7);
    end if;

    if update_nz = '1' or bit_test = '1' then    -- Z = result is zero
        if ALUOutput = x"00" then
            p(1) := '1';
        else
            p(1) := '0';
        end if;
    end if;

    if bit_test = '1' then                       -- BIT: N and V come from the memory byte itself
        p(7) := tempALU_B(7);
        p(6) := tempALU_B(6);
    end if;

    if update_c = '1' then
        p(0) := alu_carry;
    end if;

    if update_v = '1' then
        p(6) := alu_overflow;
    end if;

    if op_type = OP_FLAG then                    -- SEC, CLC, SEI, CLI, SED, CLD, CLV
        case flag_select is
            when FLAG_N => 
                p(7) := ALUFlagValue;
            when FLAG_V => 
                p(6) := ALUFlagValue;
            when FLAG_D => 
                p(3) := ALUFlagValue;
            when FLAG_I => 
                p(2) := ALUFlagValue;
            when FLAG_Z => 
                p(1) := ALUFlagValue;
            when FLAG_C => 
                p(0) := ALUFlagValue;
        end case;
    end if;
    -- dummy bits --
    p(5) := '1';                                 
    p(4) := '0';                                 
    ALUFlags <= p;
end process;


-- for control FSM
state_reg : process (clk)
begin
    if rising_edge(clk) then
        if reset = '1' then
            state <= S_FETCH;
        else
            state <= next_state;
        end if;
    end if;
end process;

control : process (state, op_type, addr_mode, reset)
begin

    IR_we <= '0';
    pc_inc <= '0';
    registers_we <= '0';
    mem_we <= '0';
    addr_sel <= ADDR_PC;
    next_state <= state;
    
    
    if reset = '0' then
        case state is

            when S_FETCH =>
                IR_we      <= '1';           -- grab the opcode from the bus
                pc_inc     <= '1';           -- step past it
                next_state <= S_EXECUTE;

            when S_EXECUTE =>
                if op_type = OP_ALU or op_type = OP_FLAG or op_type = OP_NOP then
                    case addr_mode is
                        when MODE_IMPLIED =>          -- TAX, INX, CLC, ASL A, NOP...
                            registers_we <= '1';
                            next_state <= S_FETCH;
                        when MODE_IMMEDIATE =>        -- LDA #$05, CMP #$10...
                            registers_we <= '1';        -- the operand is on data_in right now
                            pc_inc  <= '1';             -- step past the operand byte
                            next_state <= S_FETCH;
                        when others =>
                            next_state <= S_HALT;     -- not built yet
                    end case;
                else
                    next_state <= S_HALT;             -- branches, JMP, push/pull... not built yet
                end if;

            when S_HALT =>
                null;                                 -- stay here forever

        end case;
    end if;
end process;

end Behavioral;
