----------------------------------------------------------------------------------
-- NExyS project top (Nexys A7-100T)
--
--   clk_in 100 MHz -> clk_wiz_0 -> everything runs on the 40 MHz pixel clock
--   ppu_clkgen: dot_ce (PPU, ~5.39 MHz) and cpu_ce (every 3rd dot, ~1.8 MHz)
--
--   cpu_top (U6) ---- address_decoder (U3) ---+--- ram, 2 KB       (U1)
--        ^                                    +--- ppu_top          (U5, U4, VGA)
--        |                                    +--- ram as PRG ROM   (P1)
--        +-------- nmi_n ---------------------+--- controllers $4016/7 (U7), OAM DMA $4014
--
-- The CPU runs one bus cycle per master_ce (cpu_ce, paused during OAM DMA);
-- see address_decoder for the bus timing.
--
-- Bring-up: cpu_top starts at PC = $0000 (no reset vector yet), which is RAM.
-- RAM_FILE preloads RAM with a program so it has something to run;
-- PRG_FILE fills $8000-$FFFF. Both are hex bytes, one per line (see ram.vhd).
-- CPU_RESET (red button) or D on the keypad resets the whole system.
--
-- Controller 1 is a PmodKYPD on header JA: 2/5/4/6 = up/down/left/right,
-- C = A, E = B, A = select, B = start (see hexpad_controller).
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity nes_top is
    generic (
        RAM_FILE       : string   := "";
        PRG_FILE       : string   := "";
        PRG_ADDR_WIDTH : positive := 15;          -- 32 KB at $8000
        CHR_FILE       : string   := "";
        MIRROR_VERTICAL: boolean  := true
    );
    port (
        clk_in     : in  std_logic;
        cpu_resetn : in  std_logic;
        -- PmodKYPD keypad (active low)
        col        : out std_logic_vector(4 downto 1);
        row        : in  std_logic_vector(4 downto 1) := "1111";
        vga_red    : out std_logic_vector(3 downto 0);
        vga_green  : out std_logic_vector(3 downto 0);
        vga_blue   : out std_logic_vector(3 downto 0);
        vga_hsync  : out std_logic;
        vga_vsync  : out std_logic
    );
end nes_top;

architecture Behavioral of nes_top is
    -- Clocking Wizard IP (sources_1/ip/clk_wiz_0): 100 MHz -> 40 MHz
    component clk_wiz_0
        port (
            clk_out1 : out std_logic;
            locked   : out std_logic;
            clk_in1  : in  std_logic
        );
    end component;

    signal clk, locked : std_logic;
    signal rst_sync : std_logic_vector(1 downto 0) := "11";
    signal reset : std_logic;

    signal dot_ce, dot_ce_next, cpu_ce, master_ce : std_logic;

    -- CPU bus
    signal cpu_addr : std_logic_vector(15 downto 0);
    signal cpu_wdata, cpu_rdata : std_logic_vector(7 downto 0);
    signal cpu_we, nmi_n : std_logic;

    -- decoder -> devices
    signal ram_cs, ram_we : std_logic;
    signal ram_addr : std_logic_vector(10 downto 0);
    signal ram_wdata, ram_rdata : std_logic_vector(7 downto 0);
    signal ppu_cs, ppu_rw : std_logic;
    signal ppu_addr : std_logic_vector(2 downto 0);
    signal ppu_wdata, ppu_rdata : std_logic_vector(7 downto 0);
    signal prg_cs : std_logic;
    signal prg_addr : std_logic_vector(PRG_ADDR_WIDTH - 1 downto 0);
    signal prg_rdata : std_logic_vector(7 downto 0);
    signal joy_strobe, joy1_read, joy2_read : std_logic;
    signal joy1_data, joy2_data : std_logic;

    -- keypad: samp_ck strobes one column per period, 40 MHz / 40000 = 1 kHz
    constant SAMP_DIV : positive := 40000;              -- also in nes_top.xdc
    signal samp_cnt : natural range 0 to SAMP_DIV - 1 := 0;
    signal samp_ck  : std_logic := '0';
    signal keys     : std_logic_vector(8 downto 0);     -- reset key & 8 NES buttons
    signal keys_meta, keys_sync : std_logic_vector(8 downto 0) := (others => '0');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of keys_meta, keys_sync : signal is "TRUE";
begin

    ------------------------------------------------------------------ clock / reset
    clocks : clk_wiz_0
    port map (clk_in1 => clk_in, clk_out1 => clk, locked => locked);

    -- hold reset until the MMCM locks, release it synchronously
    process (clk, locked)
    begin
        if locked = '0' then
            rst_sync <= "11";
        elsif rising_edge(clk) then
            rst_sync <= rst_sync(0) & (not cpu_resetn or keys_sync(8));
        end if;
    end process;
    reset <= rst_sync(1);

    clkgen : entity work.ppu_clkgen
    port map (
        clk         => clk,
        reset       => reset,
        dot_ce      => dot_ce,
        dot_ce_next => dot_ce_next,
        cpu_ce      => cpu_ce
    );

    ------------------------------------------------------------------ U6: CPU
    cpu : entity work.cpu_top
    port map (
        clk         => clk,
        reset       => reset,
        data_in     => cpu_rdata,
        data_out    => cpu_wdata,
        data_we     => cpu_we,
        address_bus => cpu_addr,
        INP         => open,
        ce          => master_ce,
        nmi_n       => nmi_n
    );

    ------------------------------------------------------------------ U3: address decoder
    decoder : entity work.address_decoder
    generic map (PRG_ADDR_WIDTH => PRG_ADDR_WIDTH)
    port map (
        clk        => clk,
        reset      => reset,
        cpu_ce     => cpu_ce,
        master_ce  => master_ce,
        cpu_addr   => cpu_addr,
        cpu_wdata  => cpu_wdata,
        cpu_we     => cpu_we,
        cpu_rdata  => cpu_rdata,
        ram_cs     => ram_cs,
        ram_we     => ram_we,
        ram_addr   => ram_addr,
        ram_wdata  => ram_wdata,
        ram_rdata  => ram_rdata,
        ppu_cs     => ppu_cs,
        ppu_rw     => ppu_rw,
        ppu_addr   => ppu_addr,
        ppu_wdata  => ppu_wdata,
        ppu_rdata  => ppu_rdata,
        prg_cs     => prg_cs,
        prg_addr   => prg_addr,
        prg_rdata  => prg_rdata,
        joy_strobe => joy_strobe,
        joy1_read  => joy1_read,
        joy2_read  => joy2_read,
        joy1_data  => joy1_data,
        joy2_data  => joy2_data
    );

    ------------------------------------------------------------------ U1: CPU RAM
    cpu_ram : entity work.ram
    generic map (ADDR_WIDTH => 11, INIT_FILE => RAM_FILE)
    port map (
        clk      => clk,
        cs       => ram_cs,
        we       => ram_we,
        address  => ram_addr,
        data_in  => ram_wdata,
        data_out => ram_rdata
    );

    ------------------------------------------------------------------ P1: PRG ROM
    prg_rom : entity work.ram
    generic map (ADDR_WIDTH => PRG_ADDR_WIDTH, INIT_FILE => PRG_FILE)
    port map (
        clk      => clk,
        cs       => prg_cs,
        we       => '0',
        address  => prg_addr,
        data_in  => x"00",
        data_out => prg_rdata
    );

    ------------------------------------------------------------------ U5: PPU + VGA
    ppu : entity work.ppu_top
    generic map (MIRROR_VERTICAL => MIRROR_VERTICAL, CHR_FILE => CHR_FILE)
    port map (
        clk         => clk,
        reset       => reset,
        dot_ce      => dot_ce,
        dot_ce_next => dot_ce_next,
        reg_cs      => ppu_cs,
        reg_rw      => ppu_rw,
        reg_addr    => ppu_addr,
        reg_din     => ppu_wdata,
        reg_dout    => ppu_rdata,
        nmi_n       => nmi_n,
        vga_red     => vga_red,
        vga_green   => vga_green,
        vga_blue    => vga_blue,
        vga_hsync   => vga_hsync,
        vga_vsync   => vga_vsync
    );

    ------------------------------------------------------------------ U7: controllers
    -- Not reset: the scan must keep running to see the reset key released.
    process (clk)
    begin
        if rising_edge(clk) then
            if samp_cnt = SAMP_DIV - 1 then
                samp_cnt <= 0;
            else
                samp_cnt <= samp_cnt + 1;
            end if;
            if samp_cnt < SAMP_DIV / 2 then             -- registered: no glitches on samp_ck
                samp_ck <= '0';
            else
                samp_ck <= '1';
            end if;
            keys_meta <= keys;                          -- samp_ck -> clk
            keys_sync <= keys_meta;
        end if;
    end process;

    keypad : entity work.hexpad_controller
    port map (
        samp_ck     => samp_ck,
        col         => col,
        row         => row,
        nes_buttons => keys(7 downto 0),
        reset_key   => keys(8)
    );

    joy1 : entity work.nes_controller
    port map (
        clk         => clk,
        nes_buttons => keys_sync(7 downto 0),
        strobe      => joy_strobe,
        read_enable => joy1_read,
        serial_data => joy1_data
    );

    -- no second controller: no buttons pressed
    joy2_data <= '0';

end Behavioral;
