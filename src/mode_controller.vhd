-- mode_controller.vhd
-- Toggles RIGGED <-> RNG on a BTN2 press, but only while the game is idle.
library ieee;
use ieee.std_logic_1164.all;

entity mode_controller is
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;
    toggle_req : in  std_logic;   -- debounced press pulse
    idle       : in  std_logic;
    rigged     : out std_logic    -- '1' = RIGGED mode, '0' = RNG mode
  );
end entity;

architecture rtl of mode_controller is
  signal mode : std_logic := '0';   -- power-up in RNG mode
begin
  rigged <= mode;

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        mode <= '0';
      elsif toggle_req = '1' and idle = '1' then
        mode <= not mode;
      end if;
    end if;
  end process;
end architecture;
