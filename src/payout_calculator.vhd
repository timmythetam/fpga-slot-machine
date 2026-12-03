-- payout_calculator.vhd
-- Three identical symbols = WIN (+WIN_PAYOUT), anything else = LOSE (+0).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity payout_calculator is
  port (
    symbols : in  symbol_array_t;
    win     : out std_logic;
    payout  : out natural range 0 to WIN_PAYOUT
  );
end entity;

architecture rtl of payout_calculator is
  signal is_win : boolean;
begin
  is_win <= symbols(0) = symbols(1) and symbols(1) = symbols(2);
  win    <= '1' when is_win else '0';
  payout <= WIN_PAYOUT when is_win else 0;
end architecture;
