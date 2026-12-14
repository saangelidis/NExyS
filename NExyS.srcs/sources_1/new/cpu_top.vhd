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
        INP        : out std_logic;
        -- system integration (defaults keep tb_cpu working unchanged)
        ce         : in std_logic := '1';                -- one CPU cycle per pulse (master_ce from address_decoder)
        nmi_n      : in std_logic := '1';
        irq_n      :in std_logic := '1'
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
    signal y_inc : unsigned(7 downto 0);
    --------------------------------
    signal take_branch : std_logic;
    signal branch_target : std_logic_vector(15 downto 0);
    signal page_crossed : std_logic;
    -----------------
    signal SP_push, SP_pull : std_logic;
    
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
    signal SP_in, SP_out, IR_in, IR_out, DL_in, DL_out : std_logic_vector(7 downto 0);
    signal PC_in, PC_out : std_logic_vector(15 downto 0);
    signal AD_in, AD_out : std_logic_vector(15 downto 0);
    
    signal P_out : std_logic_vector(7 downto 0);
    signal RST_we, A_we, X_we, Y_we, SP_we, P_we, IR_we, PC_we, AD_we, DL_we : std_logic;
    signal RST_in, RST_out : std_logic;
    
    
    type ad_sel_t is (AD_ZP, -- ZERO PAGE 
                      AD_LO, -- low byte of an absolute address
                      AD_HI, -- high byte of an absolute address
                      AD_IND -- the target address after reading a pointer
                      ); 
    signal ad_sel : ad_sel_t; -- pick what to load on AD register
    signal index_val : std_logic_vector(7 downto 0);   -- X or Y for indexed modes, 0 otherwise    
    signal registers_we : std_logic;
    
    type dout_load_t is 
        (DOUT_ALU, 
        DOUT_PC_LO, -- for JSR/RTS instructions to load high or low byte of program counter 
        DOUT_PC_HI, 
        DOUT_P,     -- for BRK
        DOUT_P_INT,  -- for NMI & IRQ
        DOUT_DL      -- RMW: write the old value back -- source: GENAI
        ); 
    signal dout_load : dout_load_t;
    
    signal mem_from_dl, index_carry, is_rmw, is_store : std_logic; -- cycle timing fixes -- source: GENAI
    
    type addr_src_t is (ADDR_PC, ADDR_STACK, ADDR_AD, ADDR_AD_INC, ADDR_VEC_LO, ADDR_VEC_HI);
    signal addr_sel : addr_src_t;
    
    type vec_src_t is (NMI, RST, IRQ_BRK);
    signal vec_sel : vec_src_t; 
    signal vec_address : std_logic_vector(15 downto 0);
    signal set_i : std_logic;
    signal data_in_to_p : std_logic;
    
    signal PC_inc  : std_logic;
    signal pc_load : std_logic;                        -- JMP: load PC from {operand high byte, AD low}
    signal pc_ji : std_logic;                          -- JMP indirect
    signal PC_branch : std_logic;
    signal mem_we : std_logic;
    

    type state_t is (
        S_RESET_LO,     -- load the low byte of a vector instruction (NMI, RST, IRQ) to DL register 
        S_RESET_HI,     -- load the high byte of a vector instruction to the data output and load data_out & DL_out to PC
        S_FETCH,        -- load instruction into IR and if NMI or IRQ is in order, start it, otherwise increment PC 
        S_EXECUTE,      -- decode next byte and take appropriate action
        S_FETCH_BYTE,   -- read high byte of absolute address
        S_MEM,          -- AD register read/write
        S_HALT,         -- pause CPU/unsupported instructions
        S_TARGET_1,     -- read low byte of pointer - JMP (NNNN), ($nn, X) ($nn), y
        S_TARGET_2,     -- read high byte then combine with DL - JMP, JSR, RTS, RTI
        S_BRANCH,       -- add branch offset to PC
        S_LOITER,       -- idle cycle before going to S_FETCH. JSR: goes to, RTS: PC +1
        S_STACK,        -- push A/P/high byte of PC | idle and go to S_PULL
        S_PULL,         -- pull from stack
        S_JSR_LO,       -- push low byte of PC
        S_VECTOR,       -- push P (BRK & interrupts) or pull P (RTI) from stack
        S_NAP,          -- extra index / page-cross fix-up cycle   -- source: GENAI
        S_RMW_NAP,      -- RMW: write the old value back            -- source: GENAI
        S_RMW_WRITE     -- RMW: write the new value                 -- source: GENAI
        );
    signal state, next_state : state_t;
    
    signal nmi_prev, nmi_pending, is_nmi, take_nmi, nmi_done: std_logic; -- source: genAI
    signal i_prev, irq_mask, irq_line, is_irq, take_irq, irq_done : std_logic; -- source: GENAI
    signal abs_low_sum, ind_low_sum : unsigned(8 downto 0);                    -- source: GENAI
  
    begin
    INP <= '0'; 
    RST_in <= reset;
    
    -- instruction register should get data_in (whatever is fetched from a memory address in the PC)
    -- except during an NMI or IRQ where BRK ($00) should be inserted
    IR_in <= x"00" when take_nmi = '1' or take_irq = '1' else data_in;
    
    
    RST_latch : entity work.bit_latch -- for resetting
    port map(
        value_in => RST_in,
        write_enable => rst_we,
        clk => clk,
        value_out => rst_out
    );
    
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
        clk => clk,                                 -- B is 1 for BRK/PHP, 0 for NMI/IRQ **IN THE STACK** -- always 0 in the register itself
        value_out => P_out                          -- D is 'decimal mode', which does not exist on NES
    );                                              -- I is interrupt disable
                                                    -- Z is zero
                                                    -- C is carry
    -- Instruction register: Holds the current instruction opcode --
    IR : entity work.byte_register
    port map (
        value_in => IR_in,
        write_enable => IR_we,
        clk => clk,
        value_out => IR_out
    );
    
    -- Program counter: Holds the address of the next instruction to be read --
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
    
    -- address register: holds the address of the data an instruction is working on
    AD : entity work.byte_register
    generic map(
        DATA_WIDTH => 16
    )
    port map (
        value_in => AD_in,
        write_enable => AD_we,
        clk => clk,
        value_out => AD_out
    );
    -- data latch: holds the most recent value of data_in
    DL : entity work.byte_register 
    port map(
        value_in => DL_in,
        write_enable => DL_we,
        clk => clk,
        value_out => DL_out
    );
    
    DL_in <= data_in;
                
    index_val <= Xreg_out when addr_mode = MODE_ZP_X or addr_mode = MODE_ABS_X or addr_mode = MODE_IND_X else
                 Yreg_out when addr_mode = MODE_ZP_Y or addr_mode = MODE_ABS_Y else
                 x"00";
         
    y_inc <= unsigned(Yreg_out) when addr_mode = MODE_IND_Y else "00000000";
    
    with ad_sel select
        AD_in <= x"00" & std_logic_vector(unsigned(data_in) + unsigned(index_val))  when AD_ZP,  -- 8-bit add: wraps inside page zero
                 AD_out(15 downto 8) & data_in                                      when AD_LO,  -- absolute: low byte
                 std_logic_vector(unsigned(data_in & AD_out(7 downto 0))
                                  + resize(unsigned(index_val), 16))                when AD_HI,  -- absolute: high byte, 16-bit add carries into the page
                 std_logic_vector(unsigned(data_in & DL_out) + resize(y_inc, 16))   when AD_IND;
    
    -- Cycle timing: page-cross detection and store/RMW detection -- source: GENAI
    -- low-byte adds, 9 bits wide so bit 8 is the carry (= page cross)
    abs_low_sum <= ('0' & unsigned(AD_out(7 downto 0))) + ('0' & unsigned(index_val));  -- abs,X / abs,Y
    ind_low_sum <= ('0' & unsigned(DL_out)) + ('0' & y_inc);                            -- ($nn),Y
    index_carry <= ind_low_sum(8) when addr_mode = MODE_IND_Y else abs_low_sum(8);

    -- RMW reads memory and writes it back; a store only writes it
    is_rmw   <= '1' when selectDest = SEL_MEM and (selectA = SEL_MEM or selectB = SEL_MEM) else '0';
    is_store <= '1' when selectDest = SEL_MEM and is_rmw = '0' else '0';
    
    
    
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

SP_in          <=  std_logic_vector(unsigned(SP_out) - 1) when SP_push = '1' else
                   std_logic_vector(unsigned(SP_out) + 1) when SP_pull = '1' else
                   ALUOutput;                   
                   
SP_we <= '1' when SP_push = '1' or SP_pull = '1' or (registers_we = '1' and selectDest = SEL_SP) else '0';

-- selecting which register to write to --
A_we  <= registers_we when selectDest = SEL_A  else '0';
X_we  <= registers_we when selectDest = SEL_X  else '0';
Y_we  <= registers_we when selectDest = SEL_Y  else '0';
P_we  <= registers_we or data_in_to_p or set_i;   
 
-- clocking the Program Counter --
PC_in <= data_in & AD_out(7 downto 0) when pc_load   = '1' else   -- JMP $nnnn
         data_in & DL_out             when PC_ji     = '1' else   -- JMP ($nnnn)
         branch_target                when PC_branch = '1' else   -- taken branch
         std_logic_vector(unsigned(PC_out) + 1);                  -- regular increment
PC_we <= PC_inc or pc_load or PC_ji or PC_branch;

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

with vec_sel select
    vec_address <= X"FFFA" when NMI,
                   X"FFFC" when RST,
                   X"FFFE" when IRQ_BRK;

with addr_sel select
    address_bus <= PC_out when ADDR_PC,
                   x"01" & SP_out when ADDR_STACK, -- 2 byte stack addresses are always 01XX in hex
                   AD_out when ADDR_AD,
                   AD_out(15 downto 8) & std_logic_vector(unsigned(AD_out(7 downto 0)) + 1) when ADDR_AD_INC, -- AD with low byte + 1, for JMP ($NNNN)
                   vec_address when ADDR_VEC_LO,
                   std_logic_vector(unsigned(vec_address)+1) when ADDR_VEC_HI; 
                    
                    
-- clocking the data bus
with dout_load select  
    data_out <= PC_out(15 downto 8) when DOUT_PC_HI,
                PC_out(7 downto 0) when DOUT_PC_LO,
                ALUOutput when DOUT_ALU,
                DL_out when DOUT_DL,                       -- source: GENAI
                P_out or "00110000" when DOUT_P,
                P_out or "00100000" when DOUT_P_INT;

data_we <= mem_we;

process (selectA, accumulator_out, Xreg_out, Yreg_out, SP_out, P_out, data_in, DL_out, mem_from_dl)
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
        if mem_from_dl = '1' then                   -- RMW write cycle: operand from DL -- source: GENAI
            ALU_A <= DL_out;
        else    
            ALU_A <= data_in;
        end if;    
    end case;
end process;

process (selectB, accumulator_out, Xreg_out, Yreg_out, SP_out, P_out, data_in, DL_out, mem_from_dl)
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
            if mem_from_dl = '1' then               -- RMW write cycle: operand from DL -- source: GENAI
                tempALU_B <= DL_out;
            else    
                tempALU_B <= data_in;
            end if;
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

flags_next : process (P_out, ALUOutput, tempALU_B, alu_carry, alu_overflow, update_nz, update_c, update_v, bit_test, op_type, flag_select, ALUFlagValue, selectDest, set_I, data_in_to_p, data_in)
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
    
    if set_i = '1' then -- RESET
        p := p_out; -- ignore incoming values of p
        p(2) := '1'; -- set I = 1
    end if;
    
    if data_in_to_p = '1' then
        p := data_in;
    end if;
    
    -- dummy bits --
    p(5) := '1';                                 
    p(4) := '0';                                 
    ALUFlags <= p;
end process;

branching : process (ALUFlagValue, flag_select, P_out)
begin
    case flag_select is
        when FLAG_N =>
            if ALUFlagValue = P_out(7) then
                take_branch <= '1';
            else
                take_branch <= '0';
            end if;
        when FLAG_V =>
            if ALUFlagValue = P_out(6) then
                take_branch <= '1';
            else
                take_branch <= '0';
            end if;
        when FLAG_I =>
            if ALUFlagValue = P_out(2) then
                take_branch <= '1';
            else
                take_branch <= '0';
            end if;
        when FLAG_Z =>
            if ALUFlagValue = P_out(1) then
                take_branch <= '1';
            else
                take_branch <= '0';
            end if;
        when FLAG_C =>
            if ALUFlagValue = P_out(0) then
                take_branch <= '1';
            else
                take_branch <= '0';
            end if;
        when others =>
            take_branch <= '0';
     end case;   
end process;

branch_target <= std_logic_vector(unsigned(PC_out) + unsigned(resize(signed(DL_out), 16)));  
page_crossed  <= '1' when branch_target(15 downto 8) /= PC_out(15 downto 8) else '0';

-- NMI implementation: falling-edge detect, pending request, NMI-in-progress flag - SOURCE: gen AI
nmi_flags : process (clk)
begin
    if rising_edge(clk) then
        if reset = '1' then
            nmi_prev    <= '1';
            nmi_pending <= '0';
            is_nmi      <= '0';
        elsif ce = '1' then
            nmi_prev <= nmi_n;

            if nmi_prev = '1' and nmi_n = '0' then   -- falling edge: set (wins over the clear)
                nmi_pending <= '1';
            elsif take_nmi = '1' then                    -- NMI taken in S_FETCH: clear
                nmi_pending <= '0';
            end if;

            if take_nmi = '1' then                       -- sequence on
                is_nmi <= '1';
            elsif nmi_done = '1' then                    -- vector loaded: sequence finished
                is_nmi <= '0';
            end if;
        end if;
    end if;
end process;

-- IRQ: level-sensitive request, IRQ-in-progress flag, delayed I for polling -- source: GENAI
irq_flags : process (clk)
begin
    if rising_edge(clk) then
        if reset = '1' then
            irq_line <= '1';
            is_irq   <= '0';
            i_prev   <= '1';
        elsif ce = '1' then
            irq_line <= irq_n;                       -- sample the pin once per CPU cycle

            if take_irq = '1' then                   -- IRQ taken in S_FETCH
                is_irq <= '1';
            elsif irq_done = '1' then                -- IRQ vector loaded: sequence finished
                is_irq <= '0';
            end if;

            -- I as it was when the instruction started: captured at every opcode
            -- fetch, forced to 1 when an interrupt/BRK/reset sequence sets I
            if state = S_FETCH then
                i_prev <= P_out(2);
            elsif set_i = '1' then
                i_prev <= '1';
            end if;
        end if;
    end if;
end process;

-- I used for the IRQ check: the delayed value, except right after RTI, -- source: GENAI
-- whose restored I takes effect immediately (IR still holds RTI in S_FETCH)
irq_mask <= P_out(2) when op_type = OP_RTI else i_prev;

-- for control FSM
state_reg : process (clk)
begin
    if rising_edge(clk) then
        if reset = '1' then
            state <= S_RESET_LO;
        else
            state <= next_state;
        end if;
    end if;
end process;

control : process (state, op_type, addr_mode, selectDest, reset, ce, take_branch, page_crossed, rst_out, nmi_pending, is_nmi, irq_line, is_irq, P_out, index_carry, is_rmw, is_store, irq_mask)
begin
-- defaults --
    DL_we <= '0';
    IR_we <= '0';
    pc_inc <= '0';
    registers_we <= '0';
    mem_we <= '0';
    AD_we <= '0';
    ad_sel <= AD_ZP;
    pc_load <= '0';
    addr_sel <= ADDR_PC;
    next_state <= state;
    pc_ji      <= '0';
    pc_branch  <= '0';
    SP_push <= '0';
    SP_pull <= '0';
    dout_load <= DOUT_ALU;
    vec_sel <= RST;
    data_in_to_p <= '0';
    set_i <= '0';
    rst_we <= '0';
    take_nmi <= '0';
    nmi_done <= '0';
    take_irq <= '0';
    irq_done <= '0';
    mem_from_dl  <= '0';                                  -- source: GENAI

    
    if reset = '0' then
        case state is
            when S_RESET_LO =>
                addr_sel <= ADDR_VEC_LO;
                DL_we <= '1';
                if rst_out = '1' then
                    vec_sel <= RST;
                elsif is_nmi = '1' then
                    vec_sel <= NMI;
                elsif op_type = OP_BRK then
                    vec_sel <= IRQ_BRK;
                end if;
                next_state <= S_RESET_HI;
            when S_RESET_HI =>
                addr_sel <= ADDR_VEC_HI;
                PC_ji <= '1';
                set_I <= '1';
                next_state <= S_FETCH;
                if rst_out = '1' then
                    vec_sel <= RST;                
                    rst_we <= '1'; -- set reset to 0            
                elsif is_nmi = '1' then
                    vec_sel <= NMI;
                    nmi_done <= '1'; -- signal the NMI is complete
                elsif is_irq = '1' then
                    vec_sel <= IRQ_BRK;
                    irq_done <= '1';
                elsif op_type = OP_BRK then
                    vec_sel <= IRQ_BRK;
                end if;
            
            when S_FETCH =>
                IR_we <= '1';        -- grab the opcode from the bus
                next_state <= S_EXECUTE;
                if nmi_pending = '1' then
                    take_nmi <= '1';
                elsif irq_line = '0' and irq_mask = '0' then -- delayed I (polling) -- source: GENAI
                    take_irq <= '1';           
                else
                    pc_inc <= '1';
                end if;                 
                
                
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
                        when MODE_ZP | MODE_ZP_X | MODE_ZP_Y =>   -- LDA $10, STA $10,X, LDX $10,Y...
                            AD_we   <= '1';             -- latch $00nn (+X/Y) into AD
                            ad_sel <= AD_ZP;
                            pc_inc  <= '1';             -- step past the operand byte
                            if addr_mode = MODE_ZP then -- zp,X / zp,Y: +1 index cycle -- source: GENAI
                                next_state <= S_MEM;
                            else
                                next_state <= S_NAP;
                            end if;
                        when MODE_ABS | MODE_ABS_X | MODE_ABS_Y => -- LDA $1234, STA $1234,X...
                            AD_we   <= '1';             -- latch the low byte into AD
                            ad_sel <= AD_LO;
                            pc_inc  <= '1';
                            next_state <= S_FETCH_BYTE;                     
                        when MODE_IND_X | MODE_IND_Y => -- LDA ($nn, X) | LDA ($nn),Y 
                            AD_we <= '1';
                            ad_sel <= AD_ZP;
                            pc_inc <= '1';
                            if addr_mode = MODE_IND_X then -- ($nn,X): +1 index cycle -- source: GENAI
                                next_state <= S_NAP;
                            else
                                next_state <= S_TARGET_1;
                            end if;
                        when others =>
                            next_state <= S_HALT;     -- not built yet
                    end case;               
                elsif op_type = OP_BRK then
                    if is_NMI = '0' and is_IRQ = '0' then
                        pc_inc <= '1'; -- read padding byte
                    end if;
                    next_state <= S_STACK;                
                elsif op_type = OP_RTI then
                    next_state <= S_STACK; -- dummy read
                elsif op_type = OP_BRANCH and addr_mode = MODE_RELATIVE then
                    DL_we <= '1'; -- the offset is now in data_in --                
                    pc_inc <= '1';                    
                    if take_branch = '1' then
                        next_state <= S_BRANCH;
                    else
                        next_state <= S_FETCH;    
                    end if;
                elsif op_type = OP_JMP and addr_mode = MODE_ABS then  -- JMP $nnnn
                    AD_we   <= '1';                   -- latch the low byte of the target
                    ad_sel <= AD_LO;
                    pc_inc  <= '1';
                    next_state <= S_FETCH_BYTE;
                elsif op_type = OP_JMP and addr_mode = MODE_INDIRECT then -- JMP ($NNNN)
                    AD_we   <= '1';                   
                    ad_sel <= AD_LO;
                    pc_inc  <= '1';
                    next_state <= S_FETCH_BYTE;
                elsif op_type = OP_PUSH or op_type = OP_PULL then
                    next_state <= S_STACK; -- waste 1 cycle
                elsif op_type = OP_JSR then
                    DL_we <= '1'; -- read low byte
                    pc_inc <= '1';
                    next_state  <= S_LOITER;
                elsif op_type = OP_RTS then
                    next_state <= S_STACK;
                else
                    next_state <= S_HALT;             
                end if;

            when S_MEM =>                             -- operand access at the address in AD
                addr_sel <= ADDR_AD;
                if is_rmw = '1' then                  -- RMW split into 3 bus cycles -- source: GENAI
                    DL_we      <= '1';                -- RMW cycle 1: read the value into DL
                    next_state <= S_RMW_NAP;
                else
                    registers_we <= '1';              -- loads/ALU ops write dest; also updates P
                    if selectDest = SEL_MEM then
                        mem_we <= '1';                -- stores
                    end if;
                    next_state <= S_FETCH;
                end if;

            when S_RMW_NAP =>                       -- RMW cycle 2: write the old value back -- source: GENAI
                addr_sel   <= ADDR_AD;
                dout_load  <= DOUT_DL;
                mem_we     <= '1';
                next_state <= S_RMW_WRITE;

            when S_RMW_WRITE =>                       -- RMW cycle 3: write the new value, set flags -- source: GENAI
                addr_sel     <= ADDR_AD;
                mem_from_dl  <= '1';                  -- ALU operand = DL, the bus is writing
                dout_load    <= DOUT_ALU;
                mem_we       <= '1';
                registers_we <= '1';                  -- dest = SEL_MEM, so this only writes P
                next_state   <= S_FETCH;

            when S_FETCH_BYTE =>                    
                if op_type = OP_JMP and addr_mode = MODE_INDIRECT then
                    AD_we   <= '1';                   
                    ad_sel <= AD_HI;  -- high byte of an absolute address is on data_in  
                    -- has the address --
                    pc_inc  <= '1';                   
                    next_state <= S_TARGET_1;
                elsif op_type = OP_JMP then
                    pc_load    <= '1';                -- PC <= {data_in, AD low}
                    next_state <= S_FETCH;
                else
                    AD_we   <= '1';                   -- AD <= {data_in, AD low} + X/Y
                    ad_sel  <= AD_HI;
                    pc_inc  <= '1';                   -- step past the high byte
                    if (addr_mode = MODE_ABS_X or addr_mode = MODE_ABS_Y) and   -- source: GENAI
                       (is_store = '1' or is_rmw = '1' or index_carry = '1') then
                        next_state <= S_NAP;        -- fix-up cycle
                    else
                        next_state <= S_MEM;
                    end if;
                end if;
                
            when S_BRANCH =>
                pc_branch <= '1';                      
                if page_crossed = '1' then   -- the 6502 is programmed with 8 bit adders. In this code addition happens in a 16 bit register
                    next_state <= S_LOITER;  -- one extra cycle is done to preserve timing (total 4 cycles) when the addition overflows         
                else                         -- to the next page. And if it doesn't it goes to fetch
                    next_state <= S_FETCH;   -- 3 cycles          
                end if;
            when S_LOITER =>
                next_state <= S_FETCH;
                if op_type = OP_JSR then
                    next_state <= S_STACK;
                elsif op_type = OP_RTS then
                    pc_inc <= '1';
                end if;
            when S_STACK =>
                addr_sel <= ADDR_STACK;
                if op_type = OP_JSR or op_type = OP_BRK then
                    dout_load <= DOUT_PC_HI;
                    SP_push <= '1';
                    mem_we <= '1';
                    next_state <= S_JSR_LO;
                elsif op_type = OP_RTS then
                    SP_pull <= '1'; -- dummy stack pull
                    next_state <= S_PULL;
                elsif op_type = OP_RTI then
                    SP_pull <= '1'; -- dummy stack pull
                    next_state <= S_VECTOR;                
                elsif op_type = OP_PUSH then
                    SP_push <= '1';
                    mem_we <= '1';
                    next_state <= S_FETCH;
                elsif op_type = OP_PULL then
                    SP_pull <= '1';
                    next_state <= S_PULL;
                else
                    assert false report "S_STACK reached with a non-stack op_type" severity error;
                    next_state <= S_HALT;
                end if;
            when S_PULL =>
                addr_sel <= ADDR_STACK;
                if op_type = OP_PULL then  
                    registers_we <= '1';
                    next_state <= S_FETCH;
                elsif op_type = OP_RTS or op_type = OP_RTI then
                    DL_we <= '1';
                    SP_pull <= '1';
                    next_state <= S_TARGET_2;
                else
                    assert false report "S_PULL reached with a non-pulling op_type" severity error;
                    next_state <= S_HALT;
                end if;                  
            when S_JSR_LO =>
                addr_sel <= ADDR_STACK;
                dout_load <= DOUT_PC_LO;
                mem_we <= '1';
                SP_push <= '1';
                if op_type = OP_JSR then
                    next_state <= S_TARGET_2;
                elsif op_type = OP_BRK then
                    next_state <= S_VECTOR;                
                end if;
            when S_TARGET_1 =>
                -- get low byte in memory --
                addr_sel <= ADDR_AD;
                DL_we <= '1'; -- low byte in here
                next_state <= S_TARGET_2;
            when S_TARGET_2 =>
                if addr_mode = MODE_IND_X or addr_mode = MODE_IND_Y then
                    addr_sel <= ADDR_AD_INC;
                    AD_we    <= '1';
                    ad_sel   <= AD_IND;
                    if addr_mode = MODE_IND_Y and (is_store = '1' or index_carry = '1') then -- source: GENAI
                        next_state <= S_NAP;        -- fix-up cycle
                    else
                        next_state <= S_MEM;
                    end if;
                elsif op_type = OP_JSR then
                    addr_sel   <= ADDR_PC;
                    PC_ji      <= '1';
                    next_state <= S_FETCH;
                elsif op_type = OP_RTS then
                    addr_sel   <= ADDR_STACK;
                    PC_ji      <= '1';
                    next_state <= S_LOITER;
                elsif op_type = OP_RTI then
                    addr_sel   <= ADDR_STACK;
                    PC_ji      <= '1';
                    next_state <= S_FETCH;
                else
                    -- JMP ($nnnn): high byte of the target
                    addr_sel   <= ADDR_AD_INC;
                    PC_ji      <= '1';
                    next_state <= S_FETCH;
                end if;
            when S_VECTOR =>
                addr_sel <= ADDR_STACK;
                if op_type = OP_BRK then
                    if is_nmi = '0' and is_irq = '0' then
                        dout_load <= DOUT_P;
                    else
                        dout_load <= DOUT_P_INT;
                    end if;
                    SP_push <= '1';
                    mem_we <= '1';
                    next_state <= S_RESET_LO;    
                elsif op_type = OP_RTI then 
                    data_in_to_P <= '1';
                    SP_pull <= '1';
                    next_state <= S_PULL;
                end if;
            when S_NAP =>                             -- extra cycle: read AD, discard it -- source: GENAI
                addr_sel <= ADDR_AD;
                if addr_mode = MODE_IND_X then
                    next_state <= S_TARGET_1;
                else
                    next_state <= S_MEM;
                end if;    
            when S_HALT =>
                null; -- trapped forever

        end case;
    end if;

    -- Bus timing (see address_decoder): a CPU cycle lasts from one ce pulse to
    -- the next. Between pulses nothing may change, so registers and the state
    -- only update on ce. address_bus/data_we stay driven the whole cycle.
    if ce = '0' then
        -- zero the write enables
        IR_we        <= '0';
        pc_inc       <= '0';
        registers_we <= '0';
        AD_we        <= '0';
        pc_load      <= '0';
        pc_ji        <= '0';
        pc_branch    <= '0';
        DL_we        <= '0';
        SP_push      <= '0';
        SP_pull      <= '0';
        next_state   <= state;
        set_i        <= '0';
        data_in_to_p <= '0';
        RST_we       <= '0';
        take_nmi     <= '0';
        nmi_done     <= '0';
        take_irq     <= '0';
        irq_done     <= '0';
    end if;
    
    if reset = '1' then
        rst_we <= '1';
    end if;
end process;

end Behavioral;