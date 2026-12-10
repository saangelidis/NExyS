----------------------------------------------------------------------------------
-- NES PPU (2C02), U5 in the README
--
-- Runs on the system clock and advances one PPU dot each time dot_ce pulses
-- (see ppu_clkgen). One frame is 341 dots x 262 scanlines:
--   scanlines 0-239   visible
--   scanline  240     post-render (idle)
--   scanlines 241-260 vertical blank (flag + NMI set on 241, dot 1)
--   scanline  261     pre-render (flags cleared, scroll reloaded)
--
-- CPU side ($2000-$2007, mirrored every 8 bytes by the CPU decoder):
--   reg_cs is a one-clock strobe. Reads have side effects ($2002 clears vblank,
--   $2007 bumps the VRAM address), so pulse it once per CPU access. reg_dout
--   is registered: valid the clock after the strobe and held until the next read
--   (same timing as ram.vhd).
--
-- VRAM side ($0000-$3EFF: pattern tables + nametables, see ppu_vram):
--   synchronous memory, one clock of read latency. Rendering fetches take two
--   dots each, like the real chip (address on the first dot, data latched on
--   the second). $2007 accesses from the CPU borrow the bus on any clock that is
--   not the one just before a dot (dot_ce_next = '0'), so they never collide
--   with a rendering fetch.
--
-- Palette RAM ($3F00-$3F1F) and OAM (256 bytes) are internal.
--
-- Video out: one pix_we pulse per visible pixel, with its x/y and the 6-bit
-- NES colour index. The colour-emphasis bits of $2001 are not implemented.
-- Known simplifications: sprite overflow is the "correct" count > 8 test,
-- not the buggy diagonal scan of the real chip; the $2002 / vblank race and
-- OAM corruption from mid-frame $2003/$2004 writes are not modelled.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity ppu is
    port (
        clk         : in  std_logic;
        reset       : in  std_logic;
        dot_ce      : in  std_logic;                      -- one pulse per PPU dot
        dot_ce_next : in  std_logic;                      -- dot_ce will pulse on the next clock
        -- CPU register interface
        reg_cs      : in  std_logic;                      -- one-clock access strobe
        reg_rw      : in  std_logic;                      -- '1' = read, '0' = write
        reg_addr    : in  std_logic_vector(2 downto 0);   -- CPU A2..A0
        reg_din     : in  std_logic_vector(7 downto 0);
        reg_dout    : out std_logic_vector(7 downto 0);
        nmi_n       : out std_logic;                      -- active low, like the real pin
        -- VRAM bus
        vram_addr   : out std_logic_vector(13 downto 0);
        vram_rdata  : in  std_logic_vector(7 downto 0);
        vram_wdata  : out std_logic_vector(7 downto 0);
        vram_we     : out std_logic;
        -- video out
        pix_we      : out std_logic;
        pix_x       : out std_logic_vector(7 downto 0);
        pix_y       : out std_logic_vector(7 downto 0);
        pix_color   : out std_logic_vector(5 downto 0)
    );
end ppu;

architecture Behavioral of ppu is
    subtype byte_t is std_logic_vector(7 downto 0);
    type oam_bank_t is array (0 to 63) of byte_t;
    type palette_t  is array (0 to 31) of std_logic_vector(5 downto 0);
    type byte8_t    is array (0 to 7)  of byte_t;

    -- OAM, split by byte position so sprite evaluation can read a whole entry at once
    signal oam_y, oam_tile, oam_attr, oam_x : oam_bank_t := (others => x"FF");
    signal oam_we : std_logic;
    signal palette : palette_t := (others => (others => '0'));

    -- registers
    signal ctrl     : byte_t := (others => '0');   -- $2000  V P H B S I NN
    signal mask     : byte_t := (others => '0');   -- $2001  BGR s b M m G
    signal vblank, spr0_hit, spr_ovf : std_logic := '0';
    signal oam_addr : unsigned(7 downto 0) := (others => '0');
    signal io_latch : byte_t := (others => '0');   -- open-bus value
    signal read_buf : byte_t := (others => '0');   -- $2007 read buffer

    -- loopy scroll registers: v/t = yyy NN YYYYY XXXXX
    signal v, t   : std_logic_vector(14 downto 0) := (others => '0');
    signal fine_x : unsigned(2 downto 0) := (others => '0');
    signal w      : std_logic := '0';

    -- timing
    signal dot      : unsigned(8 downto 0) := (others => '0');   -- 0..340
    signal scanline : unsigned(8 downto 0) := (others => '0');   -- 0..261
    signal odd_frame : std_logic := '0';

    -- background fetch latches and shifters
    signal render_addr : std_logic_vector(13 downto 0) := (others => '0');
    signal nt_latch, pt_lo, pt_hi : byte_t := (others => '0');
    signal at_latch : std_logic_vector(1 downto 0) := "00";
    signal bg_lo, bg_hi, at_lo, at_hi : std_logic_vector(15 downto 0) := (others => '0');

    -- sprites: secondary OAM (filled during line N) and the 8 output units (used on line N+1)
    signal sec_y, sec_tile, sec_attr, sec_x : byte8_t := (others => x"FF");
    signal sec_count   : integer range 0 to 8 := 0;
    signal spr0_in_sec : std_logic := '0';         -- sprite 0 is in the list being built
    signal spr0_on_line : std_logic := '0';        -- sprite 0 is in output unit 0 this line
    signal sp_lo_latch : byte_t := (others => '0');
    signal sp_lo, sp_hi, sp_attr, sp_x : byte8_t := (others => x"00");

    -- CPU access to VRAM through $2007
    signal pend_valid, pend_we : std_logic := '0';
    signal pend_addr : std_logic_vector(13 downto 0) := (others => '0');
    signal pend_data : byte_t := (others => '0');
    signal cpu_slot, cpu_rd_done : std_logic := '0';

    function inc_coarse_x(vin : std_logic_vector(14 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(14 downto 0) := vin;
    begin
        if vin(4 downto 0) = "11111" then
            r(4 downto 0) := "00000";
            r(10) := not vin(10);                  -- next horizontal nametable
        else
            r(4 downto 0) := std_logic_vector(unsigned(vin(4 downto 0)) + 1);
        end if;
        return r;
    end function;

    function inc_y(vin : std_logic_vector(14 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(14 downto 0) := vin;
    begin
        if vin(14 downto 12) /= "111" then
            r(14 downto 12) := std_logic_vector(unsigned(vin(14 downto 12)) + 1);
        else
            r(14 downto 12) := "000";
            if vin(9 downto 5) = "11101" then      -- row 29: wrap, next vertical nametable
                r(9 downto 5) := "00000";
                r(11) := not vin(11);
            elsif vin(9 downto 5) = "11111" then   -- rows 30/31 (attribute area): wrap only
                r(9 downto 5) := "00000";
            else
                r(9 downto 5) := std_logic_vector(unsigned(vin(9 downto 5)) + 1);
            end if;
        end if;
        return r;
    end function;

    function reverse(b : byte_t) return byte_t is
        variable r : byte_t;
    begin
        for i in 0 to 7 loop
            r(i) := b(7 - i);
        end loop;
        return r;
    end function;

    -- $3F10/$3F14/$3F18/$3F1C are mirrors of $3F00/$3F04/$3F08/$3F0C
    function pal_index(a : std_logic_vector(4 downto 0)) return integer is
        variable r : std_logic_vector(4 downto 0) := a;
    begin
        if a(1 downto 0) = "00" then
            r(4) := '0';
        end if;
        return to_integer(unsigned(r));
    end function;

begin

    nmi_n <= not (vblank and ctrl(7));

    -- the CPU gets the VRAM bus on any clock that isn't feeding a rendering fetch
    cpu_slot   <= pend_valid and not dot_ce_next;
    vram_addr  <= pend_addr when cpu_slot = '1' else render_addr;
    vram_wdata <= pend_data;
    vram_we    <= cpu_slot and pend_we;

    -- OAM write port ($2004)
    oam_we <= '1' when reg_cs = '1' and reg_rw = '0' and reg_addr = "100" else '0';
    oam_write : process (clk)
        variable idx : integer range 0 to 63;
    begin
        if rising_edge(clk) then
            if oam_we = '1' then
                idx := to_integer(oam_addr(7 downto 2));
                case oam_addr(1 downto 0) is
                    when "00"   => oam_y(idx)    <= reg_din;
                    when "01"   => oam_tile(idx) <= reg_din;
                    when "10"   => oam_attr(idx) <= reg_din;
                    when others => oam_x(idx)    <= reg_din;
                end case;
            end if;
        end if;
    end process;

    main : process (clk)
        variable vv        : std_logic_vector(14 downto 0);
        variable d, sl     : integer range 0 to 511;
        variable phase     : integer range 0 to 7;
        variable rendering : std_logic;
        variable visible, prerender, render_line : boolean;
        variable bglo, bghi, atlo, athi : std_logic_vector(15 downto 0);
        -- sprite evaluation / fetch
        variable n         : integer range 0 to 63;
        variable slot      : integer range 0 to 7;
        variable diff      : unsigned(8 downto 0);
        variable height    : integer range 8 to 16;
        variable row       : std_logic_vector(3 downto 0);
        variable sp_addr   : std_logic_vector(12 downto 0);
        variable pat       : byte_t;
        -- pixel
        variable x         : integer range 0 to 255;
        variable fx        : integer range 0 to 7;
        variable bg_px, bg_pal, sp_px, sp_pal, p : std_logic_vector(1 downto 0);
        variable sp_pri, sp_zero, found : boolean;
        variable pa        : std_logic_vector(4 downto 0);
        variable color     : std_logic_vector(5 downto 0);
        variable a         : std_logic_vector(13 downto 0);
        variable quad      : std_logic_vector(1 downto 0);
    begin
        if rising_edge(clk) then
            if reset = '1' then
                ctrl <= (others => '0');  mask <= (others => '0');
                vblank <= '0';  spr0_hit <= '0';  spr_ovf <= '0';
                oam_addr <= (others => '0');
                io_latch <= (others => '0');  read_buf <= (others => '0');
                reg_dout <= (others => '0');
                v <= (others => '0');  t <= (others => '0');
                fine_x <= (others => '0');  w <= '0';
                dot <= (others => '0');  scanline <= (others => '0');
                odd_frame <= '0';
                sec_count <= 0;  spr0_in_sec <= '0';  spr0_on_line <= '0';
                pend_valid <= '0';  cpu_rd_done <= '0';
                pix_we <= '0';
            else
                pix_we <= '0';
                vv := v;

                -------------------------------------------------------------
                -- $2007 VRAM access finishing
                -------------------------------------------------------------
                if cpu_rd_done = '1' then
                    read_buf <= vram_rdata;
                end if;
                cpu_rd_done <= '0';
                if cpu_slot = '1' then
                    pend_valid  <= '0';
                    cpu_rd_done <= not pend_we;
                end if;

                -------------------------------------------------------------
                -- one PPU dot
                -------------------------------------------------------------
                if dot_ce = '1' then
                    d  := to_integer(dot);
                    sl := to_integer(scanline);
                    phase := (d - 1) mod 8;
                    rendering   := mask(3) or mask(4);
                    visible     := sl < 240;
                    prerender   := sl = 261;
                    render_line := visible or prerender;
                    if ctrl(5) = '1' then height := 16; else height := 8; end if;

                    bglo := bg_lo;  bghi := bg_hi;  atlo := at_lo;  athi := at_hi;

                    if rendering = '1' and render_line then
                        -- background shifters: shift, then reload the low byte every 8 dots
                        if (d >= 2 and d <= 257) or (d >= 322 and d <= 337) then
                            bglo := bglo(14 downto 0) & '0';
                            bghi := bghi(14 downto 0) & '0';
                            atlo := atlo(14 downto 0) & '0';
                            athi := athi(14 downto 0) & '0';
                        end if;
                        if phase = 0 and ((d >= 9 and d <= 257) or d = 329 or d = 337) then
                            bglo(7 downto 0) := pt_lo;
                            bghi(7 downto 0) := pt_hi;
                            atlo(7 downto 0) := (others => at_latch(0));
                            athi(7 downto 0) := (others => at_latch(1));
                        end if;

                        -- background fetches: NT, AT, pattern low, pattern high (2 dots each)
                        if (d >= 1 and d <= 256) or (d >= 321 and d <= 336) then
                            case phase is
                                when 0 =>
                                    render_addr <= "10" & vv(11 downto 0);
                                when 1 =>
                                    nt_latch <= vram_rdata;
                                when 2 =>
                                    render_addr <= "10" & vv(11 downto 10) & "1111" & vv(9 downto 7) & vv(4 downto 2);
                                when 3 =>
                                    -- pick the 2-bit palette for this 16x16 quadrant
                                    quad := vv(6) & vv(1);
                                    case quad is
                                        when "00"   => at_latch <= vram_rdata(1 downto 0);
                                        when "01"   => at_latch <= vram_rdata(3 downto 2);
                                        when "10"   => at_latch <= vram_rdata(5 downto 4);
                                        when others => at_latch <= vram_rdata(7 downto 6);
                                    end case;
                                when 4 =>
                                    render_addr <= '0' & ctrl(4) & nt_latch & '0' & vv(14 downto 12);
                                when 5 =>
                                    pt_lo <= vram_rdata;
                                when 6 =>
                                    render_addr <= '0' & ctrl(4) & nt_latch & '1' & vv(14 downto 12);
                                when others =>
                                    pt_hi <= vram_rdata;
                                    vv := inc_coarse_x(vv);
                            end case;
                        end if;

                        if d = 256 then
                            vv := inc_y(vv);
                        end if;
                        if d = 257 then                       -- copy horizontal scroll from t
                            vv(10) := t(10);
                            vv(4 downto 0) := t(4 downto 0);
                        end if;
                        if prerender and d >= 280 and d <= 304 then   -- copy vertical scroll from t
                            vv(14 downto 11) := t(14 downto 11);
                            vv(9 downto 5)   := t(9 downto 5);
                        end if;

                        -- sprite evaluation for the next line: one OAM entry per dot, 65-128
                        if d = 1 then
                            sec_count   <= 0;
                            spr0_in_sec <= '0';
                        end if;
                        if visible and d >= 65 and d <= 128 then
                            n := d - 65;
                            diff := scanline - unsigned('0' & oam_y(n));
                            if scanline >= unsigned('0' & oam_y(n)) and diff < height then
                                if sec_count < 8 then
                                    sec_y(sec_count)    <= oam_y(n);
                                    sec_tile(sec_count) <= oam_tile(n);
                                    sec_attr(sec_count) <= oam_attr(n);
                                    sec_x(sec_count)    <= oam_x(n);
                                    sec_count <= sec_count + 1;
                                    if n = 0 then
                                        spr0_in_sec <= '1';
                                    end if;
                                else
                                    spr_ovf <= '1';
                                end if;
                            end if;
                        end if;

                        -- sprite pattern fetches, 8 dots per slot, 257-320
                        if d >= 257 and d <= 320 then
                            oam_addr <= (others => '0');
                            slot := (d - 257) / 8;
                            diff := scanline - unsigned('0' & sec_y(slot));
                            row  := std_logic_vector(diff(3 downto 0));
                            if sec_attr(slot)(7) = '1' then       -- vertical flip
                                if height = 16 then
                                    row := not row;
                                else
                                    row(2 downto 0) := not row(2 downto 0);
                                end if;
                            end if;
                            if height = 8 then
                                sp_addr := ctrl(3) & sec_tile(slot) & '0' & row(2 downto 0);
                            else                                  -- 8x16: table from tile bit 0
                                sp_addr := sec_tile(slot)(0) & sec_tile(slot)(7 downto 1) & row(3) & '0' & row(2 downto 0);
                            end if;
                            case (d - 257) mod 8 is
                                when 4 =>
                                    render_addr <= '0' & sp_addr;
                                when 5 =>
                                    sp_lo_latch <= vram_rdata;
                                when 6 =>
                                    sp_addr(3) := '1';            -- high bit plane
                                    render_addr <= '0' & sp_addr;
                                when 7 =>
                                    if slot < sec_count then
                                        if sec_attr(slot)(6) = '1' then   -- horizontal flip
                                            sp_lo(slot) <= reverse(sp_lo_latch);
                                            sp_hi(slot) <= reverse(vram_rdata);
                                        else
                                            sp_lo(slot) <= sp_lo_latch;
                                            sp_hi(slot) <= vram_rdata;
                                        end if;
                                    else                          -- empty slot: transparent
                                        sp_lo(slot) <= (others => '0');
                                        sp_hi(slot) <= (others => '0');
                                    end if;
                                    sp_attr(slot) <= sec_attr(slot);
                                    sp_x(slot)    <= sec_x(slot);
                                when others =>
                                    null;
                            end case;
                        end if;
                        if d = 257 then
                            spr0_on_line <= spr0_in_sec;
                        end if;
                    end if;

                    bg_lo <= bglo;  bg_hi <= bghi;  at_lo <= atlo;  at_hi <= athi;

                    -- pixel output
                    if visible and d >= 1 and d <= 256 then
                        x  := d - 1;
                        fx := to_integer(fine_x);

                        bg_px := "00";  bg_pal := "00";
                        if mask(3) = '1' and (x >= 8 or mask(1) = '1') then
                            bg_px  := bghi(15 - fx) & bglo(15 - fx);
                            bg_pal := athi(15 - fx) & atlo(15 - fx);
                        end if;

                        -- first opaque sprite wins; counters tick down until a sprite's x is reached
                        sp_px := "00";  sp_pal := "00";
                        sp_pri := false;  sp_zero := false;  found := false;
                        for i in 0 to 7 loop
                            if sp_x(i) = x"00" then
                                p := sp_hi(i)(7) & sp_lo(i)(7);
                                if not found and p /= "00" then
                                    found   := true;
                                    sp_px   := p;
                                    sp_pal  := sp_attr(i)(1 downto 0);
                                    sp_pri  := sp_attr(i)(5) = '1';
                                    sp_zero := i = 0 and spr0_on_line = '1';
                                end if;
                                if rendering = '1' then
                                    sp_lo(i) <= sp_lo(i)(6 downto 0) & '0';
                                    sp_hi(i) <= sp_hi(i)(6 downto 0) & '0';
                                end if;
                            elsif rendering = '1' then
                                sp_x(i) <= std_logic_vector(unsigned(sp_x(i)) - 1);
                            end if;
                        end loop;
                        if mask(4) = '0' or (x < 8 and mask(2) = '0') then
                            sp_px := "00";
                        end if;

                        -- priority mux
                        if rendering = '0' then
                            if vv(13 downto 8) = "111111" then  -- the "background palette hack"
                                pa := vv(4 downto 0);
                            else
                                pa := "00000";
                            end if;
                        elsif bg_px = "00" and sp_px = "00" then
                            pa := "00000";
                        elsif bg_px = "00" then
                            pa := '1' & sp_pal & sp_px;
                        elsif sp_px = "00" then
                            pa := '0' & bg_pal & bg_px;
                        else
                            if sp_zero and x /= 255 then
                                spr0_hit <= '1';
                            end if;
                            if sp_pri then
                                pa := '0' & bg_pal & bg_px;
                            else
                                pa := '1' & sp_pal & sp_px;
                            end if;
                        end if;

                        color := palette(pal_index(pa));
                        if mask(0) = '1' then                  -- greyscale
                            color(3 downto 0) := "0000";
                        end if;
                        pix_we    <= '1';
                        pix_x     <= std_logic_vector(to_unsigned(x, 8));
                        pix_y     <= std_logic_vector(scanline(7 downto 0));
                        pix_color <= color;
                    end if;

                    -- status flags
                    if sl = 241 and d = 1 then
                        vblank <= '1';
                    end if;
                    if prerender and d = 1 then
                        vblank   <= '0';
                        spr0_hit <= '0';
                        spr_ovf  <= '0';
                    end if;

                    -- advance the beam; odd frames skip one dot when rendering
                    if d = 340 or (prerender and d = 339 and odd_frame = '1' and rendering = '1') then
                        dot <= (others => '0');
                        if prerender then
                            scanline  <= (others => '0');
                            odd_frame <= not odd_frame;
                        else
                            scanline <= scanline + 1;
                        end if;
                    else
                        dot <= dot + 1;
                    end if;
                end if;

                -------------------------------------------------------------
                -- CPU register access
                -------------------------------------------------------------
                if reg_cs = '1' then
                    rendering := mask(3) or mask(4);
                    render_line := scanline < 240 or scanline = 261;
                    if reg_rw = '0' then
                        io_latch <= reg_din;
                        case reg_addr is
                            when "000" =>                                   -- PPUCTRL
                                ctrl <= reg_din;
                                t(11 downto 10) <= reg_din(1 downto 0);
                            when "001" =>                                   -- PPUMASK
                                mask <= reg_din;
                            when "011" =>                                   -- OAMADDR
                                oam_addr <= unsigned(reg_din);
                            when "100" =>                                   -- OAMDATA (data in oam_write)
                                oam_addr <= oam_addr + 1;
                            when "101" =>                                   -- PPUSCROLL
                                if w = '0' then
                                    t(4 downto 0) <= reg_din(7 downto 3);
                                    fine_x <= unsigned(reg_din(2 downto 0));
                                else
                                    t(14 downto 12) <= reg_din(2 downto 0);
                                    t(9 downto 5)   <= reg_din(7 downto 3);
                                end if;
                                w <= not w;
                            when "110" =>                                   -- PPUADDR
                                if w = '0' then
                                    t(14 downto 8) <= '0' & reg_din(5 downto 0);
                                else
                                    t(7 downto 0) <= reg_din;
                                    vv := t(14 downto 8) & reg_din;
                                end if;
                                w <= not w;
                            when "111" =>                                   -- PPUDATA
                                if vv(13 downto 8) = "111111" then
                                    palette(pal_index(vv(4 downto 0))) <= reg_din(5 downto 0);
                                else
                                    pend_valid <= '1';
                                    pend_we    <= '1';
                                    pend_addr  <= vv(13 downto 0);
                                    pend_data  <= reg_din;
                                end if;
                            when others =>                                  -- $2002 is read-only
                                null;
                        end case;
                    else
                        case reg_addr is
                            when "010" =>                                   -- PPUSTATUS
                                reg_dout <= vblank & spr0_hit & spr_ovf & io_latch(4 downto 0);
                                vblank <= '0';
                                w <= '0';
                            when "100" =>                                   -- OAMDATA
                                n := to_integer(oam_addr(7 downto 2));
                                case oam_addr(1 downto 0) is
                                    when "00"   => reg_dout <= oam_y(n);
                                    when "01"   => reg_dout <= oam_tile(n);
                                    when "10"   => reg_dout <= oam_attr(n) and x"E3";  -- bits 2-4 don't exist
                                    when others => reg_dout <= oam_x(n);
                                end case;
                            when "111" =>                                   -- PPUDATA
                                a := vv(13 downto 0);
                                if vv(13 downto 8) = "111111" then
                                    -- palette reads are immediate; the buffer gets the nametable byte underneath
                                    reg_dout <= io_latch(7 downto 6) & palette(pal_index(vv(4 downto 0)));
                                    a(12) := '0';
                                else
                                    reg_dout <= read_buf;
                                end if;
                                pend_valid <= '1';
                                pend_we    <= '0';
                                pend_addr  <= a;
                            when others =>                                  -- write-only registers read open bus
                                reg_dout <= io_latch;
                        end case;
                    end if;

                    -- $2007 access moves v: +1/+32 normally, a coarse X + Y bump while rendering
                    if reg_addr = "111" then
                        if rendering = '1' and render_line then
                            vv := inc_y(inc_coarse_x(vv));
                        elsif ctrl(2) = '1' then
                            vv := std_logic_vector(unsigned(vv) + 32);
                        else
                            vv := std_logic_vector(unsigned(vv) + 1);
                        end if;
                    end if;
                end if;

                v <= vv;
            end if;
        end if;
    end process;

end Behavioral;
