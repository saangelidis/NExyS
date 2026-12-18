----------------------------------------------------------------------------------
-- OAM DMA testbench: address_decoder + oam_dma + CPU RAM + PPU, with the
-- testbench acting as the CPU (one bus cycle per master_ce, like cpu_top).
--   1. fill RAM $0300-$03FF with i xor $5A
--   2. write $4014 = $03 and count the CPU cycles the CPU is held off
--   3. read OAM back through $2003/$2004 and compare (attribute bytes read & $E3)
--   4. DMA again one cycle later, so the other parity is covered:
--      the two DMAs must take 513 and 514 cycles
-- Ends with "ALL TESTS PASSED" or a failure count.
-- source: genAI
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_oam_dma is
end tb_oam_dma;

architecture Behavioral of tb_oam_dma is
    signal clk   : std_logic := '0';
    signal reset : std_logic := '1';
    signal done  : boolean := false;

    signal dot_ce, dot_ce_next, cpu_ce, master_ce : std_logic;
    signal cpu_addr : std_logic_vector(15 downto 0) := x"0000";
    signal cpu_wdata : std_logic_vector(7 downto 0) := x"00";
    signal cpu_we : std_logic := '0';
    signal cpu_rdata : std_logic_vector(7 downto 0);

    signal ram_cs, ram_we : std_logic;
    signal ram_addr : std_logic_vector(10 downto 0);
    signal ram_wdata, ram_rdata : std_logic_vector(7 downto 0);
    signal ppu_cs, ppu_rw : std_logic;
    signal ppu_addr : std_logic_vector(2 downto 0);
    signal ppu_wdata, ppu_rdata : std_logic_vector(7 downto 0);
    signal prg_cs : std_logic;
    signal prg_addr : std_logic_vector(14 downto 0);
    signal joy_strobe, joy1_read, joy2_read : std_logic;

    signal vram_addr : std_logic_vector(13 downto 0);
    signal vram_rdata, vram_wdata : std_logic_vector(7 downto 0);
    signal vram_we, pix_we, nmi_n : std_logic;
    signal pix_x, pix_y : std_logic_vector(7 downto 0);
    signal pix_color : std_logic_vector(5 downto 0);

    -- stall measurement
    signal stalled : natural := 0;
    signal counting : boolean := false;
begin
    clk <= not clk after 12.5 ns when not done;

    clkgen : entity work.ppu_clkgen
    port map (clk => clk, reset => reset, dot_ce => dot_ce, dot_ce_next => dot_ce_next, cpu_ce => cpu_ce);

    decoder : entity work.address_decoder
    port map (
        clk => clk, reset => reset, cpu_ce => cpu_ce, master_ce => master_ce,
        cpu_addr => cpu_addr, cpu_wdata => cpu_wdata, cpu_we => cpu_we, cpu_rdata => cpu_rdata,
        ram_cs => ram_cs, ram_we => ram_we, ram_addr => ram_addr, ram_wdata => ram_wdata, ram_rdata => ram_rdata,
        ppu_cs => ppu_cs, ppu_rw => ppu_rw, ppu_addr => ppu_addr, ppu_wdata => ppu_wdata, ppu_rdata => ppu_rdata,
        prg_cs => prg_cs, prg_addr => prg_addr, prg_rdata => x"00",
        joy_strobe => joy_strobe, joy1_read => joy1_read, joy2_read => joy2_read,
        joy1_data => '0', joy2_data => '0'
    );

    cpu_ram : entity work.ram
    port map (clk => clk, cs => ram_cs, we => ram_we, address => ram_addr, data_in => ram_wdata, data_out => ram_rdata);

    ppu0 : entity work.ppu
    port map (
        clk => clk, reset => reset, dot_ce => dot_ce, dot_ce_next => dot_ce_next,
        reg_cs => ppu_cs, reg_rw => ppu_rw, reg_addr => ppu_addr, reg_din => ppu_wdata, reg_dout => ppu_rdata,
        nmi_n => nmi_n,
        vram_addr => vram_addr, vram_rdata => vram_rdata, vram_wdata => vram_wdata, vram_we => vram_we,
        pix_we => pix_we, pix_x => pix_x, pix_y => pix_y, pix_color => pix_color
    );

    vram : entity work.ppu_vram
    port map (clk => clk, addr => vram_addr, wdata => vram_wdata, we => vram_we, rdata => vram_rdata);

    -- CPU cycles that happen while the CPU is held off
    stall_count : process (clk)
    begin
        if rising_edge(clk) then
            if not counting then
                stalled <= 0;
            elsif cpu_ce = '1' and master_ce = '0' then
                stalled <= stalled + 1;
            end if;
        end if;
    end process;

    cpu : process
        variable errors : natural := 0;
        variable d : std_logic_vector(7 downto 0);
        variable expect_b : std_logic_vector(7 downto 0);
        variable first_len : natural;

        -- one CPU bus cycle: drive it, then the next master_ce ends it
        procedure bus_cycle(a : integer; we : std_logic; wd : std_logic_vector(7 downto 0);
                            rd : out std_logic_vector(7 downto 0)) is
        begin
            cpu_addr  <= std_logic_vector(to_unsigned(a, 16));
            cpu_we    <= we;
            cpu_wdata <= wd;
            wait until rising_edge(clk) and master_ce = '1';
            rd := cpu_rdata;
            cpu_we <= '0';
            cpu_addr <= x"0000";
        end procedure;

        procedure wr(a : integer; wd : std_logic_vector(7 downto 0)) is
            variable dummy : std_logic_vector(7 downto 0);
        begin
            bus_cycle(a, '1', wd, dummy);
        end procedure;

        procedure rd(a : integer; v : out std_logic_vector(7 downto 0)) is
        begin
            bus_cycle(a, '0', x"00", v);
        end procedure;

        procedure run_dma(len : out natural) is
            variable dummy : std_logic_vector(7 downto 0);
        begin
            counting <= true;
            wr(16#4014#, x"03");
            rd(16#0000#, dummy);              -- this cycle only finishes after the DMA
            len := stalled;
            counting <= false;
        end procedure;

        procedure check_oam(what : string) is
        begin
            for i in 0 to 255 loop
                wr(16#2003#, std_logic_vector(to_unsigned(i, 8)));
                rd(16#2004#, d);
                expect_b := std_logic_vector(to_unsigned(i, 8)) xor x"5A";
                if i mod 4 = 2 then
                    expect_b := expect_b and x"E3";
                end if;
                if d /= expect_b then
                    report "FAIL " & what & ": OAM[" & integer'image(i) & "] = " &
                           integer'image(to_integer(unsigned(d))) & ", expected " &
                           integer'image(to_integer(unsigned(expect_b))) severity error;
                    errors := errors + 1;
                end if;
            end loop;
        end procedure;

        variable len1, len2 : natural;
    begin
        wait for 100 ns;
        reset <= '0';
        wait until rising_edge(clk) and master_ce = '1';

        for i in 0 to 255 loop
            wr(16#0300# + i, std_logic_vector(to_unsigned(i, 8)) xor x"5A");
        end loop;

        run_dma(len1);
        check_oam("first DMA");

        -- clear OAM, shift by one cycle, and go again for the other parity
        wr(16#2003#, x"00");
        for i in 0 to 255 loop wr(16#2004#, x"00"); end loop;
        rd(16#0000#, d);
        rd(16#0000#, d);                      -- makes the gap between the two DMAs odd
        run_dma(len2);
        check_oam("second DMA");

        report "DMA lengths: " & integer'image(len1) & " and " & integer'image(len2) & " CPU cycles";
        if not ((len1 = 513 and len2 = 514) or (len1 = 514 and len2 = 513)) then
            report "FAIL DMA lengths should be 513 and 514" severity error;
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
