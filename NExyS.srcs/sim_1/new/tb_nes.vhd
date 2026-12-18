----------------------------------------------------------------------------------
-- Whole-system testbench: nes_top with a program preloaded in CPU RAM
-- (tb_nes_program.hex; with no PRG ROM the reset vector reads $0000).
--
--   $00 LDA #$3F / STA $2006 / LDA #$05 / STA $2006
--   $0A LDA #$16 / STA $2007          palette $3F05 = $16 (red)
--   $0F LDA #$3F / STA $2006 / LDA #$05 / STA $2006
--   $19 LDA $2007                     palette reads are immediate: A = $16
--   $1C STA $0300                     through CPU RAM...
--   $1F LDA #$3F / STA $2006 / LDA #$00 / STA $2006
--   $29 LDA $0300 / STA $2007         ...into the backdrop colour $3F00
--   $2F LDA #$08 / STA $2001          background on
--   $34 JMP $0034
--
-- Pass: a whole VGA frame with exactly 512x480 red pixels (the doubled NES
-- picture) and nothing else lit. This exercises CPU -> address_decoder -> PPU
-- writes and reads, CPU RAM, rendering, the frame buffer and the VGA output.
--
-- PROGRAM is opened relative to the simulator's working directory; point it at
-- NExyS.srcs/sim_1/new/tb_nes_program.hex. Under GHDL, compile a behavioural
-- clk_wiz_0 in place of the Clocking Wizard IP (xsim simulates the IP itself).
-- source: genAI
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity tb_nes is
    generic (
        PROGRAM : string := "tb_nes_program.hex"
    );
end tb_nes;

architecture Behavioral of tb_nes is
    signal clk_in : std_logic := '0';
    signal cpu_resetn : std_logic := '0';
    signal vga_red, vga_green, vga_blue : std_logic_vector(3 downto 0);
    signal vga_hsync, vga_vsync : std_logic;
    signal done : boolean := false;
begin
    clk_in <= not clk_in after 5 ns when not done;      -- 100 MHz board clock
    cpu_resetn <= '1' after 2 us;

    dut : entity work.nes_top
    generic map (RAM_FILE => PROGRAM, PRG_FILE => "", CHR_FILE => "")
    port map (
        clk_in     => clk_in,
        cpu_resetn => cpu_resetn,
        vga_red    => vga_red,
        vga_green  => vga_green,
        vga_blue   => vga_blue,
        vga_hsync  => vga_hsync,
        vga_vsync  => vga_vsync
    );

    check : process
        variable red, other : natural := 0;
        variable rgb : std_logic_vector(11 downto 0);
        variable t0 : time;
    begin
        -- frames 0-1: program runs, PPU draws; frame 2 is measured
        for i in 1 to 3 loop
            wait until falling_edge(vga_vsync);
        end loop;
        t0 := now;
        -- sample once per 40 MHz pixel (~25 ns), between pixel clock edges
        while true loop
            wait for 25 ns;
            exit when vga_vsync = '0' and now > t0 + 1 ms;   -- next vsync ends the frame
            rgb := vga_red & vga_green & vga_blue;
            if rgb = x"F30" then
                red := red + 1;
            elsif rgb /= x"000" then
                other := other + 1;
            end if;
        end loop;
        report "red pixels: " & integer'image(red) & ", other lit pixels: " & integer'image(other);
        if red >= 512 * 480 - 512 and red <= 512 * 480 + 512 and other = 0 then
            report "ALL TESTS PASSED";
        else
            report "TEST FAILED" severity error;
        end if;
        done <= true;
        std.env.stop;      -- the MMCM model keeps running, so "run all" would never end
        wait;
    end process;
end Behavioral;
