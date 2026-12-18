-- Object Attribute Memory DMA
-- Unlike a true DMA, since this is tied to the CPU clock, they can't share the memory bus 
-- So the DMA shuts of the CPU for 513 (or 514) cycles while firing
-- Still faster than load stores
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity oam_dma is
    port (
        clk       : in  std_logic;
        reset     : in  std_logic;
        cpu_ce    : in  std_logic;            
        start     : in  std_logic;
        page      : in  std_logic_vector(7 downto 0);
        active    : out std_logic;                      
        dma_addr  : out std_logic_vector(15 downto 0);
        dma_wdata : out std_logic_vector(7 downto 0);
        dma_we    : out std_logic;
        bus_rdata : in  std_logic_vector(7 downto 0)
    );
end oam_dma;

architecture Behavioral of oam_dma is
    type state_t is (S_IDLE, S_HALT, S_ALIGN, S_XFER);
    signal state   : state_t := S_IDLE;
    signal src     : std_logic_vector(7 downto 0) := (others => '0');
    signal count   : unsigned(8 downto 0) := (others => '0');   -- bit 0: 0 = get (read), 1 = put (write)
    signal data    : std_logic_vector(7 downto 0) := (others => '0');
    signal cyc_odd : std_logic := '0';                          -- parity of the current CPU cycle
begin

    active    <= '0' when state = S_IDLE else '1';
    dma_addr  <= x"2004" when state = S_XFER and count(0) = '1' else
                 src & std_logic_vector(count(8 downto 1)) when state = S_XFER else
                 src & x"00";
    dma_wdata <= data;
    dma_we    <= '1' when state = S_XFER and count(0) = '1' else '0';

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                state   <= S_IDLE;
                cyc_odd <= '0';
                count   <= (others => '0');
            elsif cpu_ce = '1' then
                cyc_odd <= not cyc_odd;
                case state is
                    when S_IDLE =>
                        if start = '1' then
                            src   <= page;
                            state <= S_HALT;
                        end if;

                    when S_HALT =>
                        count <= (others => '0');
                        if cyc_odd = '0' then        -- The DMA should only finish on even cycles (I think the APU has a slower clock)
                            state <= S_ALIGN;
                        else
                            state <= S_XFER;
                        end if;

                    when S_ALIGN =>
                        state <= S_XFER;

                    when S_XFER =>
                        if count(0) = '0' then
                            data <= bus_rdata;
                        end if;
                        if count = 511 then
                            state <= S_IDLE;
                        end if;
                        count <= count + 1;
                end case;
            end if;
        end if;
    end process;

end Behavioral;
