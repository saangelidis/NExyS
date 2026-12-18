----------------------------------------------------------------------------------
-- PPU picture testbench: loads a test scene through the $2000-$2007 register
-- port (palette, 5 CHR tiles, both nametables, OAM), turns rendering on with
-- the X scroll part way into the second nametable, and writes every finished
-- frame to frame_<n>.ppm in the simulator's working directory (open with GIMP
-- or most image viewers). Each frame is also checked for all 61440 pixels.
--
-- The scene: brick border, diamonds and a platform; four balls (one flipped
-- both ways, one behind the background); and nine diamond sprites on one line,
-- of which only eight are drawn.
-- source: genAI
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use std.textio.all;
use work.nes_palette_pkg.all;

entity tb_ppu is
    generic (
        FRAMES : positive := 4;
        SCROLL : natural  := 100          -- 0-511, the 9th bit selects the $2400 nametable
    );
end tb_ppu;

architecture Behavioral of tb_ppu is
    subtype byte_t is std_logic_vector(7 downto 0);
    type bytes_t is array (natural range <>) of byte_t;

    constant PALETTE_INIT : bytes_t(0 to 31) := (
        x"21", x"30", x"16", x"06",    -- bg 0: bricks (white mortar, red brick)
        x"21", x"1A", x"2A", x"0A",    -- bg 1: greens
        x"21", x"12", x"22", x"02",    -- bg 2: blues
        x"21", x"28", x"38", x"18",    -- bg 3: yellows
        x"21", x"16", x"30", x"06",    -- spr 0: red ball
        x"21", x"2A", x"30", x"1A",    -- spr 1: green
        x"21", x"12", x"30", x"02",    -- spr 2: blue
        x"21", x"28", x"30", x"18"     -- spr 3: yellow
    );

    -- tiles 0-4, 16 bytes each: 8 rows of bit plane 0, then 8 rows of bit plane 1
    constant CHR_INIT : bytes_t(0 to 79) := (
        -- 0: blank
        x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
        x"00", x"00", x"00", x"00", x"00", x"00", x"00", x"00",
        -- 1: brick (colour 1 mortar, 2 brick)
        x"FF", x"80", x"80", x"80", x"FF", x"08", x"08", x"08",
        x"00", x"7F", x"7F", x"7F", x"00", x"F7", x"F7", x"F7",
        -- 2: ball (1 body, 2 highlight, 3 shadow)
        x"3C", x"4E", x"DF", x"FF", x"FF", x"FF", x"7E", x"3C",
        x"00", x"30", x"20", x"00", x"00", x"03", x"06", x"3C",
        -- 3: 4x4 quarters in colours 3, 2, 0, 1
        x"F0", x"F0", x"F0", x"F0", x"0F", x"0F", x"0F", x"0F",
        x"FF", x"FF", x"FF", x"FF", x"00", x"00", x"00", x"00",
        -- 4: diamond (1 edge, 3 middle)
        x"18", x"3C", x"7E", x"FF", x"FF", x"7E", x"3C", x"18",
        x"00", x"18", x"3C", x"7E", x"7E", x"3C", x"18", x"00"
    );

    -- both nametables ($2000 and $2400), 1 KB each: 960 tiles + 64 attribute bytes
    function gen_nametables return bytes_t is
        variable r : bytes_t(0 to 2047);
        variable ntn, off, a, ax, ay, p, row, col, tile : integer;
    begin
        for i in 0 to 2047 loop
            ntn := i / 1024;
            off := i mod 1024;
            if off >= 960 then
                a  := off - 960;
                ay := a / 8;
                ax := a mod 8;
                if ay = 0 or ay = 7 then
                    p := 0;
                else
                    p := 1 + (ax + ntn) mod 3;
                end if;
                r(i) := std_logic_vector(to_unsigned(p * 16#55#, 8));  -- same palette in all 4 quadrants
            else
                row := off / 32;
                col := off mod 32;
                if row < 2 or row >= 28 then
                    tile := 1;                                      -- floor and ceiling
                elsif row = 20 - 8 * ntn and col >= 4 and col < 28 then
                    tile := 1;                                      -- a platform
                elsif ntn = 0 and row >= 8 and row < 10 and col >= 8 and col < 12 then
                    tile := 3;
                elsif row mod 6 = 4 and col mod (6 - ntn) = 2 then
                    tile := 4;                                      -- diamonds
                else
                    tile := 0;
                end if;
                r(i) := std_logic_vector(to_unsigned(tile, 8));
            end if;
        end loop;
        return r;
    end function;
    constant NT_INIT : bytes_t(0 to 2047) := gen_nametables;

    -- the four balls: start position, speed and attribute (palette, flips, priority)
    type pos_t is array (0 to 3) of unsigned(7 downto 0);
    constant BALL_X0   : pos_t := (to_unsigned(40, 8), to_unsigned(100, 8), to_unsigned(160, 8), to_unsigned(200, 8));
    constant BALL_Y0   : pos_t := (to_unsigned(40, 8), to_unsigned(60, 8),  to_unsigned(120, 8), to_unsigned(150, 8));
    constant BALL_ATTR : bytes_t(0 to 3) := (x"00", x"C1", x"02", x"23");  -- #1 flipped both ways, #3 behind bg

    function gen_oam return bytes_t is
        variable r : bytes_t(0 to 255);
        variable s : integer;
    begin
        for j in 0 to 255 loop
            s := j / 4;
            r(j) := x"FF";                          -- unused sprites: Y = $FF is below the screen
            if s < 4 then
                case j mod 4 is
                    when 0      => r(j) := std_logic_vector(BALL_Y0(s));
                    when 1      => r(j) := x"02";
                    when 2      => r(j) := BALL_ATTR(s);
                    when others => r(j) := std_logic_vector(BALL_X0(s));
                end case;
            elsif s <= 12 then                      -- nine sprites on one line: the ninth is dropped
                case j mod 4 is
                    when 0      => r(j) := std_logic_vector(to_unsigned(188, 8));
                    when 1      => r(j) := x"04";
                    when 2      => r(j) := x"01";
                    when others => r(j) := std_logic_vector(to_unsigned(8 + 26 * (s - 4), 8));
                end case;
            end if;
        end loop;
        return r;
    end function;
    constant OAM_INIT : bytes_t(0 to 255) := gen_oam;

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
    signal vram_we : std_logic;
    signal pix_we : std_logic;
    signal pix_x, pix_y : std_logic_vector(7 downto 0);
    signal pix_color : std_logic_vector(5 downto 0);
begin

    clk <= not clk after 12.5 ns when not done;    -- 40 MHz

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

    -- the "program": one register access per cpu_ce, like the CPU
    stim : process
        procedure wr(a : integer; d : byte_t) is
        begin
            wait until rising_edge(clk) and cpu_ce = '1';
            reg_cs   <= '1';
            reg_rw   <= '0';
            reg_addr <= std_logic_vector(to_unsigned(a, 3));
            reg_din  <= d;
            wait until rising_edge(clk);
            reg_cs <= '0';
        end procedure;
        variable sc : unsigned(8 downto 0);
    begin
        wait for 100 ns;
        reset <= '0';
        wr(6, x"3F"); wr(6, x"00");
        for i in PALETTE_INIT'range loop wr(7, PALETTE_INIT(i)); end loop;
        wr(6, x"00"); wr(6, x"00");
        for i in CHR_INIT'range loop wr(7, CHR_INIT(i)); end loop;
        wr(6, x"20"); wr(6, x"00");
        for i in NT_INIT'range loop wr(7, NT_INIT(i)); end loop;
        wr(3, x"00");
        for i in OAM_INIT'range loop wr(4, OAM_INIT(i)); end loop;
        sc := to_unsigned(SCROLL, 9);
        wr(5, std_logic_vector(sc(7 downto 0)));
        wr(5, x"00");
        wr(0, "1000000" & sc(8));
        wr(1, x"1E");
        wait;
    end process;

    capture : process
        type frame_t is array (0 to 256 * 240 - 1) of integer range 0 to 63;
        variable frame : frame_t := (others => 0);
        variable count : natural := 0;
        variable pixels : natural := 0;
        variable x, y : integer;
        variable rgb : std_logic_vector(11 downto 0);
        file f : text;
        variable l : line;
    begin
        wait until rising_edge(clk);
        if pix_we = '1' then
            x := to_integer(unsigned(pix_x));
            y := to_integer(unsigned(pix_y));
            frame(y * 256 + x) := to_integer(unsigned(pix_color));
            pixels := pixels + 1;
            if x = 255 and y = 239 then
                assert pixels = 256 * 240 or count = 0
                    report "frame " & integer'image(count) & " had " & integer'image(pixels) & " pixels"
                    severity error;
                pixels := 0;
                file_open(f, "frame_" & integer'image(count) & ".ppm", write_mode);
                write(l, string'("P3 256 240 15"));
                writeline(f, l);
                for i in 0 to 256 * 240 - 1 loop
                    rgb := NES_PALETTE(frame(i));
                    write(l, integer'image(to_integer(unsigned(rgb(11 downto 8)))) & " " &
                             integer'image(to_integer(unsigned(rgb(7 downto 4)))) & " " &
                             integer'image(to_integer(unsigned(rgb(3 downto 0)))));
                    writeline(f, l);
                end loop;
                file_close(f);
                report "wrote frame_" & integer'image(count) & ".ppm";
                count := count + 1;
                if count = FRAMES then
                    done <= true;
                    wait;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
