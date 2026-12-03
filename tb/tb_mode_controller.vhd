-- tb_mode_controller.vhd: toggles only when idle, reset returns to RNG.
library ieee;
use ieee.std_logic_1164.all;

entity tb_mode_controller is
end entity;

architecture sim of tb_mode_controller is
  constant T : time := 8 ns;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal toggle, idle, rigged : std_logic := '0';
  signal done : boolean := false;
begin
  clk <= not clk after T / 2 when not done;

  dut : entity work.mode_controller
    port map (clk => clk, rst => rst, toggle_req => toggle, idle => idle,
              rigged => rigged);

  stim : process
    procedure pulse is
    begin
      wait until falling_edge(clk);
      toggle <= '1';
      wait until falling_edge(clk);
      toggle <= '0';
      wait for 2 * T;
    end procedure;
  begin
    wait for 3 * T;
    rst <= '0';
    assert rigged = '0' report "FAIL: should start in RNG mode" severity failure;

    idle <= '1';
    pulse;
    assert rigged = '1' report "FAIL: idle toggle to RIGGED" severity failure;
    pulse;
    assert rigged = '0' report "FAIL: idle toggle back to RNG" severity failure;

    idle <= '0';                                   -- spinning
    pulse;
    assert rigged = '0' report "FAIL: mode changed during spin" severity failure;

    idle <= '1';
    pulse;
    assert rigged = '1' report "FAIL: toggle after spin" severity failure;

    rst <= '1'; wait for 2 * T; rst <= '0';
    assert rigged = '0' report "FAIL: reset did not restore RNG" severity failure;

    report "PASS tb_mode_controller";
    done <= true;
    wait;
  end process;
end architecture;
