-- tb_prng.vhd: state never zero, rejection sampling only yields 0/1/2,
-- and the three symbols come out close to 1/3 each.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity tb_prng is
end entity;

architecture sim of tb_prng is
  constant T : time := 8 ns;
  constant N : natural := 30000;
  signal clk : std_logic := '0';
  signal value : std_logic_vector(31 downto 0);
  signal symbol : symbol_t;
  signal valid : std_logic;
  signal done : boolean := false;
begin
  clk <= not clk after T / 2 when not done;

  dut : entity work.prng
    port map (clk => clk, rst => '0', value => value,
              symbol => symbol, symbol_valid => valid);

  check : process
    type counts_t is array (0 to 2) of natural;
    variable counts : counts_t := (0, 0, 0);
    variable accepted, rejected : natural := 0;
    variable share : real;
  begin
    while accepted < N loop
      wait until rising_edge(clk);
      assert unsigned(value) /= 0 report "FAIL: PRNG reached zero state" severity failure;
      if valid = '1' then
        assert symbol /= "11" report "FAIL: invalid symbol accepted" severity failure;
        counts(to_integer(symbol)) := counts(to_integer(symbol)) + 1;
        accepted := accepted + 1;
      else
        assert symbol = "11" report "FAIL: valid symbol rejected" severity failure;
        rejected := rejected + 1;
      end if;
    end loop;
    for s in 0 to 2 loop
      share := real(counts(s)) / real(N);
      report "symbol " & integer'image(s) & ": " & integer'image(counts(s))
        & " (" & integer'image(integer(share * 1000.0)) & " per mille)";
      assert share > 0.31 and share < 0.357
        report "FAIL: symbol distribution outside 1/3 +/- 2.3%" severity failure;
    end loop;
    report "rejected samples: " & integer'image(rejected) & " of "
      & integer'image(rejected + accepted);
    report "PASS tb_prng";
    done <= true;
    wait;
  end process;
end architecture;
