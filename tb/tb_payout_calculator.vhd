-- tb_payout_calculator.vhd: all 27 symbol combinations.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity tb_payout_calculator is
end entity;

architecture sim of tb_payout_calculator is
  signal symbols : symbol_array_t;
  signal win : std_logic;
  signal payout : natural range 0 to WIN_PAYOUT;
begin
  dut : entity work.payout_calculator
    port map (symbols => symbols, win => win, payout => payout);

  stim : process
    variable wins : natural := 0;
  begin
    for a in 0 to 2 loop
      for b in 0 to 2 loop
        for c in 0 to 2 loop
          symbols <= (to_unsigned(a, 2), to_unsigned(b, 2), to_unsigned(c, 2));
          wait for 1 ns;
          if a = b and b = c then
            assert win = '1' and payout = 10
              report "FAIL: three of a kind not paid" severity failure;
            wins := wins + 1;
          else
            assert win = '0' and payout = 0
              report "FAIL: losing combination paid" severity failure;
          end if;
        end loop;
      end loop;
    end loop;
    assert wins = 3 report "FAIL: expected exactly 3 winning combinations" severity failure;
    report "PASS tb_payout_calculator (27 combinations, 3 wins)";
    wait;
  end process;
end architecture;
