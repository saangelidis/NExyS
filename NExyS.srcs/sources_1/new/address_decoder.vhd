----------------------------------------------------------------------------------
-- CPU address decoder / bus controller, U3 in the README
--
-- CPU memory map:
--   $0000-$1FFF  2 KB RAM (U1), mirrored every $0800
--   $2000-$3FFF  PPU registers (U5), mirrored every 8 bytes
--   $4014        OAM DMA (oam_dma.vhd): copies $XX00-$XXFF to $2004, CPU halted 513/514 cycles
--   $4016        write bit 0: controller strobe / read: controller 1 (U7)
--   $4017        read: controller 2 (APU frame counter writes are ignored)
--   $4000-$401F  other APU / IO registers: not implemented, read open bus
--   $8000-$FFFF  PRG ROM (cartridge P1), 2**PRG_ADDR_WIDTH bytes, mirrored
--   everything else reads open bus (the last value seen on the data bus)
--
-- Bus cycle (one per cpu_ce):
--   The bus master (cpu_top or ppu_demo) runs on master_ce. It sets address,
--   data_out and data_we after one master_ce edge, and the next master_ce
--   edge ends the cycle: reads are sampled from cpu_rdata then, and writes
--   happen then. So between two master_ce pulses the master must hold its
--   outputs steady, and data_we must be a level for the whole cycle.
--     - memories read continuously, so cpu_rdata is ready long before the end
--     - PPU register reads are strobed once, on the first clock of the cycle
--       (they have side effects); writes are strobed on the last clock, after
--       read-modify-write data has settled
--   master_ce is cpu_ce with the DMA stall applied; use it for the CPU's ce.
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity address_decoder is
    generic (
        PRG_ADDR_WIDTH : positive := 15            -- 15 = 32 KB (NROM-256), 14 = 16 KB mirrored
    );
    port (
        clk        : in  std_logic;
        reset      : in  std_logic;
        cpu_ce     : in  std_logic;                -- from ppu_clkgen
        master_ce  : out std_logic;                -- cpu_ce, held off during OAM DMA
        -- bus master (CPU)
        cpu_addr   : in  std_logic_vector(15 downto 0);
        cpu_wdata  : in  std_logic_vector(7 downto 0);
        cpu_we     : in  std_logic;
        cpu_rdata  : out std_logic_vector(7 downto 0);
        -- CPU RAM (U1)
        ram_cs     : out std_logic;
        ram_we     : out std_logic;
        ram_addr   : out std_logic_vector(10 downto 0);
        ram_wdata  : out std_logic_vector(7 downto 0);
        ram_rdata  : in  std_logic_vector(7 downto 0);
        -- PPU registers (U5)
        ppu_cs     : out std_logic;
        ppu_rw     : out std_logic;
        ppu_addr   : out std_logic_vector(2 downto 0);
        ppu_wdata  : out std_logic_vector(7 downto 0);
        ppu_rdata  : in  std_logic_vector(7 downto 0);
        -- PRG ROM (P1)
        prg_cs     : out std_logic;
        prg_addr   : out std_logic_vector(PRG_ADDR_WIDTH - 1 downto 0);
        prg_rdata  : in  std_logic_vector(7 downto 0);
        -- controllers (U7): standard 4021 shift register interface
        joy_strobe : out std_logic;                -- $4016 bit 0: '1' = reload buttons
        joy1_read  : out std_logic;                -- one-clock pulse after $4016 is read: shift
        joy2_read  : out std_logic;                -- same for $4017
        joy1_data  : in  std_logic;                -- current serial bit, '1' = pressed
        joy2_data  : in  std_logic
    );
end address_decoder;

architecture Behavioral of address_decoder is
    type region_t is (R_RAM, R_PPU, R_IO, R_PRG, R_NONE);
    signal region : region_t;

    -- the bus as seen by the targets: the CPU's, or the DMA's while it runs
    signal bus_addr  : std_logic_vector(15 downto 0);
    signal bus_wdata : std_logic_vector(7 downto 0);
    signal bus_we    : std_logic;
    signal bus_rdata : std_logic_vector(7 downto 0);
    signal bus_start : std_logic := '0';          -- first clock of a bus cycle

    signal open_bus  : std_logic_vector(7 downto 0) := (others => '0');
    signal io_rdata  : std_logic_vector(7 downto 0) := (others => '0');

    -- OAM DMA
    signal dma_start, dma_active, dma_we : std_logic;
    signal dma_addr  : std_logic_vector(15 downto 0);
    signal dma_wdata : std_logic_vector(7 downto 0);
begin

    -- $4014 write, on the cpu_ce that ends the CPU's write cycle
    dma_start <= '1' when cpu_ce = '1' and dma_active = '0' and cpu_we = '1'
                          and cpu_addr = x"4014" else '0';

    dma : entity work.oam_dma
    port map (
        clk       => clk,
        reset     => reset,
        cpu_ce    => cpu_ce,
        start     => dma_start,
        page      => cpu_wdata,
        active    => dma_active,
        dma_addr  => dma_addr,
        dma_wdata => dma_wdata,
        dma_we    => dma_we,
        bus_rdata => bus_rdata
    );

    master_ce <= cpu_ce and not dma_active;

    bus_addr  <= cpu_addr  when dma_active = '0' else dma_addr;
    bus_wdata <= cpu_wdata when dma_active = '0' else dma_wdata;
    bus_we    <= cpu_we    when dma_active = '0' else dma_we;

    region <= R_RAM  when bus_addr(15 downto 13) = "000" else
              R_PPU  when bus_addr(15 downto 13) = "001" else
              R_IO   when bus_addr(15 downto 5)  = "01000000000" else
              R_PRG  when bus_addr(15) = '1' else
              R_NONE;

    -- RAM: reads every clock, writes on the last clock of the cycle
    ram_cs    <= '1' when region = R_RAM else '0';
    ram_we    <= bus_we and cpu_ce when region = R_RAM else '0';
    ram_addr  <= bus_addr(10 downto 0);
    ram_wdata <= bus_wdata;

    -- PPU: exactly one strobe per access
    ppu_cs    <= ((not bus_we and bus_start) or (bus_we and cpu_ce)) when region = R_PPU else '0';
    ppu_rw    <= not bus_we;
    ppu_addr  <= bus_addr(2 downto 0);
    ppu_wdata <= bus_wdata;

    -- PRG ROM: read only
    prg_cs    <= '1' when region = R_PRG else '0';
    prg_addr  <= bus_addr(PRG_ADDR_WIDTH - 1 downto 0);

    with region select
        bus_rdata <= ram_rdata when R_RAM,
                     ppu_rdata when R_PPU,
                     io_rdata  when R_IO,
                     prg_rdata when R_PRG,
                     open_bus  when others;
    cpu_rdata <= bus_rdata;

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                bus_start  <= '0';
                open_bus   <= (others => '0');
                io_rdata   <= (others => '0');
                joy_strobe <= '0';
                joy1_read  <= '0';
                joy2_read  <= '0';
            else
                bus_start <= cpu_ce;
                joy1_read <= '0';
                joy2_read <= '0';

                -- IO reads: latch the answer at the start of the cycle, then shift the controller
                if bus_start = '1' and bus_we = '0' and region = R_IO then
                    io_rdata <= open_bus;
                    if bus_addr(4 downto 0) = "10110" then          -- $4016
                        io_rdata <= open_bus(7 downto 5) & "0000" & joy1_data;
                        joy1_read <= '1';
                    elsif bus_addr(4 downto 0) = "10111" then       -- $4017
                        io_rdata <= open_bus(7 downto 5) & "0000" & joy2_data;
                        joy2_read <= '1';
                    end if;
                end if;

                if cpu_ce = '1' then
                    -- end of a bus cycle
                    if bus_we = '1' then
                        open_bus <= bus_wdata;
                    else
                        open_bus <= bus_rdata;
                    end if;

                    if bus_we = '1' and region = R_IO then
                        if bus_addr(4 downto 0) = "10110" then      -- $4016: controller strobe
                            joy_strobe <= bus_wdata(0);
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
