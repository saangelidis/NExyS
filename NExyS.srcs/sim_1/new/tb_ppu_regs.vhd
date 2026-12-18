----------------------------------------------------------------------------------
-- Self-checking PPU register test: drives $2000-$2007 directly (one access
-- per cpu_ce, like the CPU) and checks read-back behaviour and status flags.
-- Ends with "ALL TESTS PASSED" or a failure count.
-- source: genAI
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_ppu_regs is
end tb_ppu_regs;

architecture Behavioral of tb_ppu_regs is
    signal clk   : std_logic := '0';
    signal reset : std_logic := '1';
    signal done  : boolean := false;
    signal dot_ce, dot_ce_next, cpu_ce : std_logic;
    signal reg_cs, reg_rw : std_logic := '0';
    signal reg_addr : std_logic_vector(2 downto 0) := "000";
    signal reg_din, reg_dout : std_logic_vector(7 downto 0) := x"00";
    signal nmi_n : std_logic;
    signal vram_addr : std_logic_vector(13 downto 0);
    signal vram_rdata, vram_wdata : std_logic_vector(7 downto 0);
    signal vram_we, pix_we : std_logic;
    signal pix_x, pix_y : std_logic_vector(7 downto 0);
    signal pix_color : std_logic_vector(5 downto 0);
begin
    clk <= not clk after 12.5 ns when not done;

    clkgen : entity work.ppu_clkgen
    port map (clk => clk, reset => reset, dot_ce => dot_ce, dot_ce_next => dot_ce_next, cpu_ce => cpu_ce);

    dut : entity work.ppu
    port map (
        clk => clk, reset => reset, dot_ce => dot_ce, dot_ce_next => dot_ce_next,
        reg_cs => reg_cs, reg_rw => reg_rw, reg_addr => reg_addr, reg_din => reg_din, reg_dout => reg_dout,
        nmi_n => nmi_n,
        vram_addr => vram_addr, vram_rdata => vram_rdata, vram_wdata => vram_wdata, vram_we => vram_we,
        pix_we => pix_we, pix_x => pix_x, pix_y => pix_y, pix_color => pix_color
    );

    vram : entity work.ppu_vram
    port map (clk => clk, addr => vram_addr, wdata => vram_wdata, we => vram_we, rdata => vram_rdata);

    stim : process
        variable errors : natural := 0;
        variable data : std_logic_vector(7 downto 0);

        procedure access_reg(a : integer; rw : std_logic; d : std_logic_vector(7 downto 0)) is
        begin
            wait until rising_edge(clk) and cpu_ce = '1';
            reg_cs   <= '1';
            reg_rw   <= rw;
            reg_addr <= std_logic_vector(to_unsigned(a, 3));
            reg_din  <= d;
            wait until rising_edge(clk);
            reg_cs <= '0';
        end procedure;

        procedure wr(a : integer; d : std_logic_vector(7 downto 0)) is
        begin
            access_reg(a, '0', d);
        end procedure;

        procedure rd(a : integer; d : out std_logic_vector(7 downto 0)) is
        begin
            access_reg(a, '1', x"00");
            wait until rising_edge(clk);
            d := reg_dout;
        end procedure;

        procedure expect(a : integer; value : std_logic_vector(7 downto 0); what : string) is
            variable got : std_logic_vector(7 downto 0);
        begin
            rd(a, got);
            if got /= value then
                report "FAIL " & what & ": got " & integer'image(to_integer(unsigned(got))) &
                       ", expected " & integer'image(to_integer(unsigned(value))) severity error;
                errors := errors + 1;
            end if;
        end procedure;

        procedure wait_vblank is
            variable s : std_logic_vector(7 downto 0);
        begin
            loop
                rd(2, s);
                exit when s(7) = '1';
            end loop;
        end procedure;
    begin
        wait for 100 ns;
        reset <= '0';

        -- $2007 writes and buffered reads (nametable)
        wr(6, x"21"); wr(6, x"00");
        wr(7, x"AA"); wr(7, x"BB");
        wr(6, x"21"); wr(6, x"00");
        rd(7, data);                                     -- primes the read buffer
        expect(7, x"AA", "$2007 buffered read 1");
        expect(7, x"BB", "$2007 buffered read 2");

        -- +32 increment mode
        wr(0, x"04");
        wr(6, x"22"); wr(6, x"00");
        wr(7, x"11"); wr(7, x"22");                      -- $2200, $2220
        wr(0, x"00");
        wr(6, x"22"); wr(6, x"20");
        rd(7, data);
        expect(7, x"22", "+32 increment");

        -- palette: immediate reads, $3F10 mirrors $3F00
        wr(6, x"3F"); wr(6, x"01");
        wr(7, x"2A");
        wr(6, x"3F"); wr(6, x"10");
        wr(7, x"0F");
        wr(6, x"3F"); wr(6, x"01");
        expect(7, x"2A", "palette read");
        wr(6, x"3F"); wr(6, x"00");
        expect(7, x"0F", "$3F10 mirror");

        -- OAM read-back, attribute bits 2-4 read as 0
        wr(3, x"02"); wr(4, x"FF");
        wr(3, x"02");
        expect(4, x"E3", "OAM attribute mask");

        -- vertical mirroring: $2800 is $2000
        wr(6, x"20"); wr(6, x"05"); wr(7, x"5A");
        wr(6, x"28"); wr(6, x"05");
        rd(7, data);
        expect(7, x"5A", "nametable mirroring");

        -- set up a frame for the status flags:
        -- tile 1 solid in CHR, whole nametable = tile 1, sprite 0 + 9 sprites on one line
        wr(6, x"00"); wr(6, x"10");
        for i in 0 to 7 loop wr(7, x"FF"); end loop;
        wr(6, x"20"); wr(6, x"00");
        for i in 0 to 959 loop wr(7, x"01"); end loop;
        wr(3, x"00");
        for s in 0 to 63 loop
            if s = 0 then
                wr(4, x"20"); wr(4, x"01"); wr(4, x"00"); wr(4, x"40");   -- sprite 0 over the bg
            elsif s <= 9 then
                wr(4, x"80"); wr(4, x"01"); wr(4, x"00"); wr(4, std_logic_vector(to_unsigned(s * 16, 8)));
            else
                wr(4, x"FF"); wr(4, x"00"); wr(4, x"00"); wr(4, x"00");
            end if;
        end loop;
        wr(5, x"00"); wr(5, x"00");
        wait_vblank;
        wr(1, x"1E");
        expect(2, x"1E", "flags clear before rendering");   -- low 5 bits: last value written
        wait_vblank;                                     -- one rendered frame later
        wr(6, x"00"); wr(6, x"00");                      -- so the low 5 open-bus bits read 0
        expect(2, x"60", "sprite 0 hit + overflow");

        -- NMI follows vblank when enabled
        wr(0, x"80");
        wait until nmi_n = '0' for 20 ms;
        if nmi_n /= '0' then
            report "FAIL NMI never asserted" severity error;
            errors := errors + 1;
        end if;

        if errors = 0 then
            report "ALL TESTS PASSED";
        else
            report integer'image(errors) & " TEST(S) FAILED" severity error;
        end if;
        done <= true;
        wait;
    end process;
end Behavioral;
