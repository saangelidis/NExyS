----------------------------------------------------------------------------------
-- OAM DMA ($4014), part of the 2A03 in a real NES
--
-- A CPU write of $XX to $4014 copies $XX00-$XXFF into PPU OAM through $2004
-- while the CPU is halted. Cycle-accurate length, like the real chip:
--   1 halt cycle
-- + 1 alignment cycle if the next cycle would be a "put" (odd) cycle
-- + 256 x (read $XXnn on a get cycle, write $2004 on a put cycle)
-- = 513 or 514 CPU cycles.
--
-- While active = '1' this unit is the bus master: address_decoder switches the
-- bus over to dma_addr / dma_wdata / dma_we and holds the CPU's master_ce low.
-- It follows the same bus timing as the CPU: one bus cycle per cpu_ce, read
-- data (bus_rdata) sampled on the cpu_ce that ends the cycle.
-- The halt / alignment cycles read $XX00 (the real chip repeats the CPU's read
-- there; $XX00 never has side effects: $2000 and $4000 read open bus).
----------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity oam_dma is
    port (
        clk       : in  std_logic;
        reset     : in  std_logic;
        cpu_ce    : in  std_logic;                      -- every CPU cycle, DMA or not
        -- trigger from the $4014 write (on the cpu_ce that ends that cycle)
        start     : in  std_logic;
        page      : in  std_logic_vector(7 downto 0);
        -- bus master side
        active    : out std_logic;                      -- '1' = DMA owns the bus, CPU halted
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
                -- one CPU cycle just ended
                cyc_odd <= not cyc_odd;
                case state is
                    when S_IDLE =>
                        if start = '1' then
                            src   <= page;
                            state <= S_HALT;
                        end if;

                    when S_HALT =>
                        -- reads must land on get (even) cycles; the next cycle's
                        -- parity is not cyc_odd
                        count <= (others => '0');
                        if cyc_odd = '0' then        -- next cycle is odd: wait one more
                            state <= S_ALIGN;
                        else
                            state <= S_XFER;
                        end if;

                    when S_ALIGN =>
                        state <= S_XFER;

                    when S_XFER =>
                        if count(0) = '0' then
                            data <= bus_rdata;       -- get: latch the source byte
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
