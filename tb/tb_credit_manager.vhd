-- tb_credit_manager.vhd: no underflow at 0, saturation at MAX_CREDITS, reset.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity tb_credit_manager is
end entity;

architecture sim of tb_credit_manager is
  constant T : time := 8 ns;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal charge, award : std_logic := '0';
  signal credits_lo, credits_hi : credits_t;
  signal afford_lo : std_logic;
  signal finished : boolean := false;
begin
  clk <= not clk after T / 2 when not finished;

  dut_lo : entity work.credit_manager
    generic map (INIT_CREDITS => 2)
    port map (clk => clk, rst => rst, charge => charge, award => '0', amount => 10,
              credits => credits_lo, can_afford => afford_lo);

  dut_hi : entity work.credit_manager
    generic map (INIT_CREDITS => MAX_CREDITS - 5)
    port map (clk => clk, rst => rst, charge => '0', award => award, amount => 10,
              credits => credits_hi, can_afford => open);

  stim : process
    procedure pulse(signal s : out std_logic) is
    begin
      wait until falling_edge(clk); s <= '1';
      wait until falling_edge(clk); s <= '0';
    end procedure;
  begin
    wait for 3 * T; rst <= '0'; wait for T;
    pulse(charge); pulse(charge);
    assert to_integer(credits_lo) = 0 and afford_lo = '0' report "FAIL: 2 - 2" severity failure;
    pulse(charge);
    assert to_integer(credits_lo) = 0 report "FAIL: went below zero" severity failure;

    pulse(award);
    assert to_integer(credits_hi) = MAX_CREDITS report "FAIL: no saturation" severity failure;
    pulse(award);
    assert to_integer(credits_hi) = MAX_CREDITS report "FAIL: overflow past max" severity failure;

    rst <= '1'; wait for 2 * T; rst <= '0'; wait for T;
    assert to_integer(credits_lo) = 2 and to_integer(credits_hi) = MAX_CREDITS - 5
      report "FAIL: reset value" severity failure;
    report "PASS tb_credit_manager";
    finished <= true;
    wait;
  end process;
end architecture;
