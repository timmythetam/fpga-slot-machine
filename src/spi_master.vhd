-- spi_master.vhd
-- Write-only SPI master, mode 0 (CPOL=0, CPHA=0), MSB first, one byte per
-- transfer. MOSI changes while SCK is low; the LCD samples on SCK rising.
-- SCK frequency = clk / (2 * HALF_PERIOD). HALF_PERIOD = 5 at 125 MHz gives
-- 12.5 MHz (80 ns cycle, ST7735S write cycle minimum is 66 ns).
-- DC is held for the whole byte; CS is low only while a byte is sent.
library ieee;
use ieee.std_logic_1164.all;

entity spi_master is
  generic (HALF_PERIOD : positive := 5);
  port (
    clk      : in  std_logic;
    rst      : in  std_logic;
    start    : in  std_logic;                     -- pulse; ignored when busy
    data     : in  std_logic_vector(7 downto 0);
    is_data  : in  std_logic;                     -- '0' command, '1' data
    busy     : out std_logic;
    done     : out std_logic;                     -- pulse when byte sent
    spi_sck  : out std_logic;
    spi_mosi : out std_logic;
    spi_cs_n : out std_logic;
    spi_dc   : out std_logic
  );
end entity;

architecture rtl of spi_master is
  signal shreg    : std_logic_vector(7 downto 0) := (others => '0');
  signal bit_cnt  : natural range 0 to 7 := 0;
  signal div_cnt  : natural range 0 to HALF_PERIOD - 1 := 0;
  signal sck      : std_logic := '0';
  signal active   : std_logic := '0';
  signal finish   : std_logic := '0';   -- last half period before CS high
begin
  busy     <= active;
  spi_sck  <= sck;
  spi_mosi <= shreg(7);

  process (clk)
  begin
    if rising_edge(clk) then
      done <= '0';
      if rst = '1' then
        active   <= '0';
        finish   <= '0';
        sck      <= '0';
        spi_cs_n <= '1';
        spi_dc   <= '0';
        div_cnt  <= 0;
      elsif active = '0' then
        if start = '1' then
          shreg    <= data;
          spi_dc   <= is_data;
          spi_cs_n <= '0';
          bit_cnt  <= 7;
          div_cnt  <= 0;
          active   <= '1';
        end if;
      elsif div_cnt /= HALF_PERIOD - 1 then
        div_cnt <= div_cnt + 1;
      else
        div_cnt <= 0;
        if finish = '1' then
          finish   <= '0';
          active   <= '0';
          spi_cs_n <= '1';
          done     <= '1';
        elsif sck = '0' then
          sck <= '1';                               -- LCD samples here
        else
          sck <= '0';
          if bit_cnt = 0 then
            finish <= '1';                          -- hold CS for t_CHW
          else
            shreg   <= shreg(6 downto 0) & '0';
            bit_cnt <= bit_cnt - 1;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
