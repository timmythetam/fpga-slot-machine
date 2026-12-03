-- button_debounce.vhd
-- Two-flop synchroniser, counter debouncer and rising-edge detector.
-- btn_level : debounced button state
-- btn_press : single-cycle pulse on each debounced press (holding the
--             button never produces a second pulse)
library ieee;
use ieee.std_logic_1164.all;

entity button_debounce is
  generic (DEBOUNCE_CYCLES : positive := 2_500_000);  -- 20 ms @ 125 MHz
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;
    btn_in    : in  std_logic;   -- raw, asynchronous, active high
    btn_level : out std_logic;
    btn_press : out std_logic
  );
end entity;

architecture rtl of button_debounce is
  signal sync   : std_logic_vector(1 downto 0) := "00";
  signal stable : std_logic := '0';
  signal count  : natural range 0 to DEBOUNCE_CYCLES - 1 := 0;
begin
  btn_level <= stable;

  process (clk)
  begin
    if rising_edge(clk) then
      sync      <= sync(0) & btn_in;
      btn_press <= '0';
      if rst = '1' then
        sync   <= "00";
        stable <= '0';
        count  <= 0;
      elsif sync(1) = stable then
        count <= 0;                       -- input agrees: restart window
      elsif count = DEBOUNCE_CYCLES - 1 then
        stable    <= sync(1);             -- held long enough: accept
        btn_press <= sync(1);             -- pulse only on 0 -> 1
        count     <= 0;
      else
        count <= count + 1;
      end if;
    end if;
  end process;
end architecture;
