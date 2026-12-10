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
use work.decode_pkg.all;

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity testbench is

end testbench;

architecture Behavioral of testbench is    
    signal clk : std_logic := '0';
    signal reset   : std_logic;
    signal data_in, data_out : std_logic_vector(7 downto 0);
    signal data_we : std_logic;
    signal address : std_logic_vector(15 downto 0);
    signal INP     : std_logic;

    type mem_t is array (0 to 65535) of std_logic_vector(7 downto 0);
    -- The program runs from $0000, which is inside zero page, so zero page data
    -- lives at $80 and up to keep it clear of the code. Results are stored to
    -- memory and checked by the check process at the bottom.
    signal mem : mem_t := (
        -- implied / immediate ------------------------------------------------------
        16#00# => x"A9", 16#01# => x"05",                    -- LDA #$05
        16#02# => x"AA",                                     -- TAX          X=05
        16#03# => x"E8",                                     -- INX          X=06
        16#04# => x"18",                                     -- CLC
        16#05# => x"69", 16#06# => x"10",                    -- ADC #$10     A=15
        16#07# => x"C9", 16#08# => x"15",                    -- CMP #$15     Z=1, C=1
        16#09# => x"85", 16#0A# => x"B0",                    -- STA $B0      [B0]=15
        16#0B# => x"86", 16#0C# => x"B1",                    -- STX $B1      [B1]=06
        -- zero page ----------------------------------------------------------------
        16#0D# => x"A9", 16#0E# => x"05",                    -- LDA #$05
        16#0F# => x"85", 16#10# => x"80",                    -- STA $80      [80]=05
        16#11# => x"A2", 16#12# => x"03",                    -- LDX #$03
        16#13# => x"95", 16#14# => x"80",                    -- STA $80,X    [83]=05
        16#15# => x"A5", 16#16# => x"A0",                    -- LDA $A0      A=42
        16#17# => x"E6", 16#18# => x"80",                    -- INC $80      [80]=06
        16#19# => x"06", 16#1A# => x"83",                    -- ASL $83      [83]=0A
        16#1B# => x"A0", 16#1C# => x"02",                    -- LDY #$02
        16#1D# => x"B6", 16#1E# => x"9E",                    -- LDX $9E,Y    X=[A0]=42
        16#1F# => x"86", 16#20# => x"B2",                    -- STX $B2      [B2]=42
        16#21# => x"A2", 16#22# => x"01",                    -- LDX #$01
        16#23# => x"B5", 16#24# => x"FF",                    -- LDA $FF,X    wraps to $0000: A=A9
        16#25# => x"18",                                     -- CLC
        16#26# => x"65", 16#27# => x"83",                    -- ADC $83      A=A9+0A=B3
        16#28# => x"85", 16#29# => x"B3",                    -- STA $B3      [B3]=B3
        -- absolute -----------------------------------------------------------------
        16#2A# => x"A9", 16#2B# => x"37",                    -- LDA #$37
        16#2C# => x"8D", 16#2D# => x"00", 16#2E# => x"02",   -- STA $0200    [0200]=37
        16#2F# => x"EE", 16#30# => x"00", 16#31# => x"02",   -- INC $0200    [0200]=38
        16#32# => x"A2", 16#33# => x"01",                    -- LDX #$01
        16#34# => x"BD", 16#35# => x"FF", 16#36# => x"02",   -- LDA $02FF,X  page cross: A=[0300]=5A
        16#37# => x"9D", 16#38# => x"00", 16#39# => x"02",   -- STA $0200,X  [0201]=5A
        16#3A# => x"A0", 16#3B# => x"03",                    -- LDY #$03
        16#3C# => x"BE", 16#3D# => x"00", 16#3E# => x"03",   -- LDX $0300,Y  X=[0303]=C3
        16#3F# => x"4C", 16#40# => x"48", 16#41# => x"00",   -- JMP $0048
        16#42# => x"A9", 16#43# => x"EE",                    -- LDA #$EE     skipped by the JMP
        16#44# => x"8D", 16#45# => x"12", 16#46# => x"02",   -- STA $0212    skipped by the JMP
        16#48# => x"8E", 16#49# => x"10", 16#4A# => x"02",   -- STX $0210    [0210]=C3
        16#4B# => x"AD", 16#4C# => x"00", 16#4D# => x"02",   -- LDA $0200    A=38
        16#4E# => x"18",                                     -- CLC
        16#4F# => x"6D", 16#50# => x"01", 16#51# => x"02",   -- ADC $0201    A=38+5A=92
        16#52# => x"8D", 16#53# => x"11", 16#54# => x"02",   -- STA $0211    [0211]=92
        16#55# => x"0E", 16#56# => x"11", 16#57# => x"02",   -- ASL $0211    [0211]=24
        16#58# => x"99", 16#59# => x"FE", 16#5A# => x"01",   -- STA $01FE,Y  page cross: [0201]=92
        -- $005B is $00 = BRK, which the FSM can't do yet, so it halts there
        -- data ---------------------------------------------------------------------
        16#A0#  => x"42",
        16#300# => x"5A",
        16#303# => x"C3",
        others  => x"00"
    );
        
    begin
          uut : entity work.cpu_top        -- "unit under test"
    port map (
        clk         => clk,
        reset       => reset,
        data_in     => data_in,
        data_out    => data_out,
        data_we     => data_we,
        address_bus => address,
        INP         => INP
    );

    clk   <= not clk after 5 ns;         -- 10 ns period = 100 MHz
    reset <= '1', '0' after 20 ns;       -- hold reset for two clock edges, then let go
    
    -- memory read: answers straight away
    data_in <= mem(to_integer(unsigned(address)));

    -- memory write: on the clock edge, when the CPU says so
    mem_write : process (clk)
    begin
        if rising_edge(clk) then
            if data_we = '1' then
                mem(to_integer(unsigned(address))) <= data_out;
            end if;
        end if;
    end process;

    -- self-check: once the program has halted, compare the stored results
    check : process
        variable errors : natural := 0;
        procedure expect(addr : natural; value : std_logic_vector(7 downto 0); what : string) is
        begin
            if mem(addr) /= value then
                report "FAIL " & what & ": [" & integer'image(addr) & "] = " &
                       integer'image(to_integer(unsigned(mem(addr)))) & ", expected " &
                       integer'image(to_integer(unsigned(value))) severity error;
                errors := errors + 1;
            end if;
        end procedure;
    begin
        wait for 3 us;                                   -- program finishes in ~2 us
        expect(16#00B0#, x"15", "immediate: LDA/ADC");
        expect(16#00B1#, x"06", "implied: TAX/INX");
        expect(16#0080#, x"06", "zp: STA/INC");
        expect(16#0083#, x"0A", "zp,X: STA, zp ASL");
        expect(16#00B2#, x"42", "zp,Y: LDX");
        expect(16#00B3#, x"B3", "zp,X wrap + zp ADC");
        expect(16#0200#, x"38", "abs: STA/INC");
        expect(16#0201#, x"92", "abs,Y page cross STA");
        expect(16#0210#, x"C3", "abs,Y: LDX");
        expect(16#0211#, x"24", "abs: ADC/STA/ASL");
        expect(16#0212#, x"00", "JMP skipped code");
        if errors = 0 then
            report "ALL TESTS PASSED" severity note;
        else
            report integer'image(errors) & " TEST(S) FAILED" severity failure;
        end if;
        wait;
    end process;
    
end Behavioral;
