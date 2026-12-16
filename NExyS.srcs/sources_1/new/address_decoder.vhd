----------------------------------------------------------------------------------
-- Bus controller
--
-- CPU memory map:
--   $0000-$1FFF  2 KB RAM
--   $2000-$3FFF  PPU registers
--   $4014        OAM DMA
--   $4016        write bit 0: controller strobe / read: controller 1
--   $4017        read: controller 2
--   $4000-$401F  not implemented
--   $8000-$FFFF  PRG ROM
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity address_decoder is
    generic (
        PRG_ADDR_WIDTH : positive := 15            
    );
    port (
        clk        : in  std_logic;
        reset      : in  std_logic;
        cpu_ce     : in  std_logic;             
        master_ce  : out std_logic;               

        cpu_addr   : in  std_logic_vector(15 downto 0);
        cpu_wdata  : in  std_logic_vector(7 downto 0);
        cpu_we     : in  std_logic;
        cpu_rdata  : out std_logic_vector(7 downto 0);
        
        ram_cs     : out std_logic;
        ram_we     : out std_logic;
        ram_addr   : out std_logic_vector(10 downto 0);
        ram_wdata  : out std_logic_vector(7 downto 0);
        ram_rdata  : in  std_logic_vector(7 downto 0);

        ppu_cs     : out std_logic;
        ppu_rw     : out std_logic;
        ppu_addr   : out std_logic_vector(2 downto 0);
        ppu_wdata  : out std_logic_vector(7 downto 0);
        ppu_rdata  : in  std_logic_vector(7 downto 0);

        prg_cs     : out std_logic;
        prg_addr   : out std_logic_vector(PRG_ADDR_WIDTH - 1 downto 0);
        prg_rdata  : in  std_logic_vector(7 downto 0);
        
        joy_strobe : out std_logic;                
        joy1_read  : out std_logic;                
        joy2_read  : out std_logic;               
        joy1_data  : in  std_logic;              
        joy2_data  : in  std_logic
    );
end address_decoder;

architecture Behavioral of address_decoder is
    type region_t is (R_RAM, R_PPU, R_IO, R_PRG, R_NONE);
    signal region : region_t;

    signal bus_addr  : std_logic_vector(15 downto 0);
    signal bus_wdata : std_logic_vector(7 downto 0);
    signal bus_we    : std_logic;
    signal bus_rdata : std_logic_vector(7 downto 0);
    signal bus_start : std_logic := '0';          -- first clock of a bus cycle

    signal open_bus  : std_logic_vector(7 downto 0) := (others => '0');
    signal io_rdata  : std_logic_vector(7 downto 0) := (others => '0');

    signal dma_start, dma_active, dma_we : std_logic;
    signal dma_addr  : std_logic_vector(15 downto 0);
    signal dma_wdata : std_logic_vector(7 downto 0);
begin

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

    ram_cs    <= '1' when region = R_RAM else '0';
    ram_we    <= bus_we and cpu_ce when region = R_RAM else '0';
    ram_addr  <= bus_addr(10 downto 0);
    ram_wdata <= bus_wdata;

    ppu_cs    <= ((not bus_we and bus_start) or (bus_we and cpu_ce)) when region = R_PPU else '0';
    ppu_rw    <= not bus_we;
    ppu_addr  <= bus_addr(2 downto 0);
    ppu_wdata <= bus_wdata;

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

                if bus_start = '1' and bus_we = '0' and region = R_IO then
                    io_rdata <= open_bus;
                    if bus_addr(4 downto 0) = "10110" then          
                        io_rdata <= open_bus(7 downto 5) & "0000" & joy1_data;
                        joy1_read <= '1';
                    elsif bus_addr(4 downto 0) = "10111" then       
                        io_rdata <= open_bus(7 downto 5) & "0000" & joy2_data;
                        joy2_read <= '1';
                    end if;
                end if;

                if cpu_ce = '1' then
                    if bus_we = '1' then
                        open_bus <= bus_wdata;
                    else
                        open_bus <= bus_rdata;
                    end if;

                    if bus_we = '1' and region = R_IO then
                        if bus_addr(4 downto 0) = "10110" then      
                            joy_strobe <= bus_wdata(0);
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
