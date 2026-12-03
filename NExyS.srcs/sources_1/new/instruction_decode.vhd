----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 12/01/2026 01:02:30 PM
-- Design Name: 
-- Module Name: instruction_decode - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: Combinational 6502 opcode decoder. Takes the opcode held in the
--              instruction register and produces the control signals for it.
--              Cycle-by-cycle sequencing is left to a separate control FSM.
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

-- To use decode types - "use work.decode_pkg.all;"
package decode_pkg is

    
    type op_type_t is (
        OP_ALU,      
        OP_BRANCH,   
        OP_FLAG,     
        OP_PUSH,
        OP_PULL,     
        OP_JMP,
        OP_JSR,
        OP_RTS,
        OP_RTI,
        OP_BRK,
        OP_NOP,
        OP_ILLEGAL   -- undocumented opcode
    );

    type addr_mode_t is (
        MODE_IMPLIED,     -- also accumulator and stack instructions
        MODE_IMMEDIATE,   -- #nn
        MODE_ZP,          -- nn
        MODE_ZP_X,        -- nn,X
        MODE_ZP_Y,        -- nn,Y
        MODE_ABS,         -- nnnn
        MODE_ABS_X,       -- nnnn,X
        MODE_ABS_Y,       -- nnnn,Y
        MODE_INDIRECT,    -- (nnnn), JMP only
        MODE_IND_X,       -- (nn,X)
        MODE_IND_Y,       -- (nn),Y
        MODE_RELATIVE     -- branches
    );

    type data_sel_t is (SEL_NONE, SEL_A, SEL_X, SEL_Y, SEL_SP, SEL_P, SEL_MEM);

    type carry_sel_t is (CARRY_ZERO, CARRY_ONE, CARRY_FLAG);

    type flag_sel_t is (FLAG_N, FLAG_V, FLAG_D, FLAG_I, FLAG_Z, FLAG_C);

    constant ALU_ADD : std_logic_vector(2 downto 0) := "000";
    constant ALU_AND : std_logic_vector(2 downto 0) := "001";
    constant ALU_OR  : std_logic_vector(2 downto 0) := "010";
    constant ALU_XOR : std_logic_vector(2 downto 0) := "011";
    constant ALU_SR  : std_logic_vector(2 downto 0) := "100";

end package decode_pkg;


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use work.decode_pkg.all;

entity instruction_decode is
port(
    opcode       : in  std_logic_vector(7 downto 0);
    -- sequencing --
    op_type      : out op_type_t;
    addr_mode    : out addr_mode_t;
    -- datapath --
    ALU_Control  : out std_logic_vector(2 downto 0);
    src_a        : out data_sel_t;                    -- drives ALU register_1
    src_b        : out data_sel_t;                    -- drives ALU register_2
    invert_b     : out std_logic;                     -- complement src_b before the ALU
    carry_sel    : out carry_sel_t;
    dest         : out data_sel_t;
    -- status register --
    update_nz    : out std_logic;                     -- N and Z from the result
    update_c     : out std_logic;                     -- C from ALU carry_out
    update_v     : out std_logic;                     -- V from ALU overflow
    bit_test     : out std_logic;                     -- BIT: Z from the result, N/V from operand bits 7/6
    flag_sel     : out flag_sel_t;                    -- flag for OP_BRANCH / OP_FLAG
    flag_value   : out std_logic
);
end instruction_decode;

architecture Behavioral of instruction_decode is

begin

    -- Opcodes are laid out as aaabbbcc. bbb and cc give the addressing mode,
    -- apart from the exceptions handled below.
    -- The result is meaningless when op_type = OP_ILLEGAL.
    mode_decode : process(opcode)
    begin
        addr_mode <= MODE_IMPLIED;

        case opcode(4 downto 2) is
            when "000" =>
                if opcode(1 downto 0) = "01" then
                    addr_mode <= MODE_IND_X;
                elsif opcode(7) = '1' then
                    addr_mode <= MODE_IMMEDIATE;      -- LDY, CPY, CPX, LDX
                elsif opcode = x"20" then
                    addr_mode <= MODE_ABS;            -- JSR
                end if;                               -- BRK, RTI, RTS are implied
            when "001" =>
                addr_mode <= MODE_ZP;

            when "010" =>
                if opcode(1 downto 0) = "01" then
                    addr_mode <= MODE_IMMEDIATE;
                end if;

            when "011" =>
                if opcode = x"6C" then
                    addr_mode <= MODE_INDIRECT;       -- JMP (nnnn)
                else
                    addr_mode <= MODE_ABS;
                end if;
            when "100" =>
                if opcode(1 downto 0) = "01" then
                    addr_mode <= MODE_IND_Y;
                else
                    addr_mode <= MODE_RELATIVE;
                end if;
            when "101" =>
                if opcode = x"96" or opcode = x"B6" then
                    addr_mode <= MODE_ZP_Y;           -- STX, LDX
                else
                    addr_mode <= MODE_ZP_X;
                end if;
            when "110" =>
                if opcode(1 downto 0) = "01" then
                    addr_mode <= MODE_ABS_Y;
                end if;
            when "111" =>
                if opcode = x"BE" then
                    addr_mode <= MODE_ABS_Y;          -- LDX
                else
                    addr_mode <= MODE_ABS_X;
                end if;
            when others => null;
        end case;
    end process;

    op_decode : process(opcode)
        variable op_sel  : std_logic_vector(2 downto 0);  
        variable column  : std_logic_vector(4 downto 0);   
        variable operand : data_sel_t;                     
    begin
        op_sel  := opcode(7 downto 5);
        column  := opcode(4 downto 0);
        operand := SEL_MEM;

        op_type     <= OP_ALU;
        ALU_Control <= ALU_OR;
        src_a       <= SEL_NONE;
        src_b       <= SEL_NONE;
        invert_b    <= '0';
        carry_sel   <= CARRY_ZERO;
        dest        <= SEL_NONE;
        update_nz   <= '0';
        update_c    <= '0';
        update_v    <= '0';
        bit_test    <= '0';
        flag_sel    <= FLAG_C;
        flag_value  <= opcode(5);

        if opcode = x"89" or opcode = x"9C" or opcode = x"9E" then
            op_type <= OP_ILLEGAL;
        else
            case column is
                when "00001" | "00101" | "01001" | "01101" |
                     "10001" | "10101" | "11001" | "11101" =>
                    src_a <= SEL_A; src_b <= SEL_MEM; dest <= SEL_A; update_nz <= '1';
                    case op_sel is
                        when "000" => ALU_Control <= ALU_OR;                  
                        when "001" => ALU_Control <= ALU_AND;                  
                        when "010" => ALU_Control <= ALU_XOR;                 
                        when "011" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_FLAG;
                            update_c <= '1'; update_v <= '1';
                        when "100" =>                                          
                            src_b <= SEL_NONE; dest <= SEL_MEM; update_nz <= '0';
                        when "101" =>                                          
                            src_a <= SEL_MEM; src_b <= SEL_NONE;
                        when "110" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE; invert_b <= '1';
                            dest <= SEL_NONE; update_c <= '1';
                        when "111" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_FLAG; invert_b <= '1';
                            update_c <= '1'; update_v <= '1';
                        when others => null;
                    end case;
                when "00110" | "01110" | "10110" | "11110" | "01010" =>
                    if column = "01010" then
                        operand := SEL_A;
                    else
                        operand := SEL_MEM;
                    end if;
                    case op_sel is
                        when "000" =>                                          
                            ALU_Control <= ALU_ADD;
                            src_a <= operand; src_b <= operand; dest <= operand;
                            update_nz <= '1'; update_c <= '1';
                        when "001" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_FLAG;
                            src_a <= operand; src_b <= operand; dest <= operand;
                            update_nz <= '1'; update_c <= '1';
                        when "010" =>                                          
                            ALU_Control <= ALU_SR;
                            src_a <= operand; dest <= operand;
                            update_nz <= '1'; update_c <= '1';
                        when "011" =>                                          
                            ALU_Control <= ALU_SR; carry_sel <= CARRY_FLAG;
                            src_a <= operand; dest <= operand;
                            update_nz <= '1'; update_c <= '1';
                        when "100" =>                                          
                            src_a <= SEL_X; dest <= operand;
                            if column = "01010" then
                                update_nz <= '1';                              
                            end if;
                        when "101" =>                                         
                            src_a <= operand; dest <= SEL_X; update_nz <= '1';
                        when "110" =>                                         
                            if column = "01010" then
                                operand := SEL_X;
                            end if;
                            ALU_Control <= ALU_ADD; invert_b <= '1';
                            src_a <= operand; dest <= operand; update_nz <= '1';
                        when "111" =>                                          
                            if column = "01010" then
                                op_type <= OP_NOP;
                            else
                                ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE;
                                src_a <= SEL_MEM; dest <= SEL_MEM; update_nz <= '1';
                            end if;
                        when others => null;
                    end case;
                when "11010" =>
                    case op_sel is
                        when "100" => src_a <= SEL_X;  dest <= SEL_SP;                  
                        when "101" => src_a <= SEL_SP; dest <= SEL_X; update_nz <= '1';  
                        when others => op_type <= OP_ILLEGAL;
                    end case;
                when "00010" =>
                    case op_sel is
                        when "101" => src_a <= SEL_MEM; dest <= SEL_X; update_nz <= '1';
                        when others => op_type <= OP_ILLEGAL;
                    end case;
                when "00100" | "01100" =>
                    case op_sel is
                        when "001" =>                                          -- BIT
                            ALU_Control <= ALU_AND;
                            src_a <= SEL_A; src_b <= SEL_MEM; bit_test <= '1';
                        when "010" | "011" =>                                  -- JMP
                            if column = "01100" then
                                op_type <= OP_JMP;
                            else
                                op_type <= OP_ILLEGAL;
                            end if;
                        when "100" =>                                          -- STY
                            src_a <= SEL_Y; dest <= SEL_MEM;
                        when "101" =>                                          
                            src_a <= SEL_MEM; dest <= SEL_Y; update_nz <= '1';
                        when "110" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE; invert_b <= '1';
                            src_a <= SEL_Y; src_b <= SEL_MEM; update_nz <= '1'; update_c <= '1';
                        when "111" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE; invert_b <= '1';
                            src_a <= SEL_X; src_b <= SEL_MEM; update_nz <= '1'; update_c <= '1';
                        when others => op_type <= OP_ILLEGAL;
                    end case;
                when "10100" | "11100" =>
                    case op_sel is
                        when "100" => src_a <= SEL_Y;   dest <= SEL_MEM;                 
                        when "101" => src_a <= SEL_MEM; dest <= SEL_Y; update_nz <= '1';
                        when others => op_type <= OP_ILLEGAL;
                    end case;
                when "00000" =>
                    case op_sel is
                        when "000" => op_type <= OP_BRK;
                        when "001" => op_type <= OP_JSR;
                        when "010" => op_type <= OP_RTI;
                        when "011" => op_type <= OP_RTS;
                        when "101" =>                                          
                            src_a <= SEL_MEM; dest <= SEL_Y; update_nz <= '1';
                        when "110" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE; invert_b <= '1';
                            src_a <= SEL_Y; src_b <= SEL_MEM; update_nz <= '1'; update_c <= '1';
                        when "111" =>                                          
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE; invert_b <= '1';
                            src_a <= SEL_X; src_b <= SEL_MEM; update_nz <= '1'; update_c <= '1';
                        when others => op_type <= OP_ILLEGAL;
                    end case;
                when "01000" =>
                    case op_sel is
                        when "000" =>                                          
                            op_type <= OP_PUSH; src_a <= SEL_P;   dest <= SEL_MEM;
                        when "001" =>                                          
                            op_type <= OP_PULL; src_a <= SEL_MEM; dest <= SEL_P;
                        when "010" =>                                          
                            op_type <= OP_PUSH; src_a <= SEL_A;   dest <= SEL_MEM;
                        when "011" =>                                          
                            op_type <= OP_PULL; src_a <= SEL_MEM; dest <= SEL_A; update_nz <= '1';
                        when "100" =>                                          
                            ALU_Control <= ALU_ADD; invert_b <= '1';
                            src_a <= SEL_Y; dest <= SEL_Y; update_nz <= '1';
                        when "101" =>                                          -- TAY
                            src_a <= SEL_A; dest <= SEL_Y; update_nz <= '1';
                        when "110" =>                                          -- INY
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE;
                            src_a <= SEL_Y; dest <= SEL_Y; update_nz <= '1';
                        when "111" =>                                          -- INX
                            ALU_Control <= ALU_ADD; carry_sel <= CARRY_ONE;
                            src_a <= SEL_X; dest <= SEL_X; update_nz <= '1';
                        when others => null;
                    end case;
                when "10000" =>
                    op_type <= OP_BRANCH;
                    case op_sel(2 downto 1) is
                        when "00"   => flag_sel <= FLAG_N;                     
                        when "01"   => flag_sel <= FLAG_V;                     
                        when "10"   => flag_sel <= FLAG_C;                     
                        when others => flag_sel <= FLAG_Z;                    
                    end case;        
                when "11000" =>
                    op_type <= OP_FLAG;
                    case op_sel is
                        when "000" | "001" => flag_sel <= FLAG_C;              
                        when "010" | "011" => flag_sel <= FLAG_I;              
                        when "100"         =>                                          
                            op_type <= OP_ALU;
                            src_a <= SEL_Y; dest <= SEL_A; update_nz <= '1';
                        when "101"         => flag_sel <= FLAG_V; flag_value <= '0';   
                        when others        => flag_sel <= FLAG_D;             
                    end case;
                when others => op_type <= OP_ILLEGAL;
            end case;
        end if;
    end process;

end Behavioral;
