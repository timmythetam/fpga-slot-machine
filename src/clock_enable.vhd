-- clock_enable.vhd
-- One-cycle enable pulse every DIVIDE clock cycles (e.g. a 1 ms tick).
-- Everything runs on the single 125 MHz clock; no derived clocks.
library ieee;
use ieee.std_logic_1164.all;

entity clock_enable is
  generic (DIVIDE : positive := 125_000);   -- 125 MHz / 125000 = 1 kHz
  port (
    clk  : in  std_logic;
    rst  : in  std_logic;
    tick : out std_logic
  );
end entity;

architecture rtl of clock_enable is
  signal count : natural range 0 to DIVIDE - 1 := 0;
begin
  process (clk)
  begin
    if rising_edge(clk) then
      tick <= '0';
      if rst = '1' then
        count <= 0;
      elsif count = DIVIDE - 1 then
        count <= 0;
        tick  <= '1';
      else
        count <= count + 1;
      end if;
    end if;
  end process;
end architecture;
