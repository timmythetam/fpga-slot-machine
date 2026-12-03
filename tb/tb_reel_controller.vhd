-- tb_reel_controller.vhd
-- Three reels with the real timetable (0/1/2 s start, 3/4/5 s stop, 250 ms
-- changes), one tick = 1 ms. Checks for every reel:
--   * first change exactly at its start time, then every 250 ms
--   * active only between start and stop
--   * shows its predetermined final symbol from its stop time on
--   * never changes after stopping
-- Run for several different final-symbol sets.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity tb_reel_controller is
end entity;

architecture sim of tb_reel_controller is
  constant T : time := 8 ns;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal tick, start : std_logic := '0';
  signal finals, display : symbol_array_t;
  signal active, stopped : std_logic_vector(0 to 2);
  signal done : boolean := false;
  constant INIT : symbol_array_t := (SYM_CHERRY, SYM_HEART, SYM_SEVEN);
begin
  clk <= not clk after T / 2 when not done;

  g : for i in 0 to 2 generate
    dut : entity work.reel_controller
      generic map (START_MS => REEL_START_MS(i), STOP_MS => REEL_STOP_MS(i),
                   CHANGE_MS => SYMBOL_CHANGE_MS, INIT_SYMBOL => INIT(i))
      port map (clk => clk, rst => rst, tick_ms => tick, start => start,
                final_symbol => finals(i), display => display(i),
                active => active(i), stopped => stopped(i));
  end generate;

  stim : process
    type sets_t is array (0 to 3) of symbol_array_t;
    constant SETS : sets_t := ((SYM_SEVEN, SYM_SEVEN, SYM_SEVEN),
                               (SYM_CHERRY, SYM_HEART, SYM_SEVEN),
                               (SYM_HEART, SYM_HEART, SYM_CHERRY),
                               (SYM_CHERRY, SYM_CHERRY, SYM_CHERRY));
    variable before : symbol_array_t;
    variable changes : natural;
    variable expect_change, expect_active : boolean;
  begin
    wait for 3 * T;
    rst <= '0';
    for s in SETS'range loop
      changes := 0;
      wait until falling_edge(clk);
      finals <= SETS(s);
      start <= '1';
      wait until falling_edge(clk);
      start <= '0';
      for tm in 0 to 6000 loop
        before := display;
        -- one 1 ms tick
        tick <= '1';
        wait until falling_edge(clk);
        tick <= '0';
        wait until falling_edge(clk);
        for i in 0 to 2 loop
          expect_change := tm >= REEL_START_MS(i) and tm < REEL_STOP_MS(i)
                           and (tm - REEL_START_MS(i)) mod SYMBOL_CHANGE_MS = 0;
          expect_active := tm >= REEL_START_MS(i) and tm < REEL_STOP_MS(i);
          if expect_change then
            assert display(i) = next_symbol(before(i))
              report "FAIL: reel " & integer'image(i + 1) & " did not change at "
                & integer'image(tm) & " ms" severity failure;
            changes := changes + 1;
          elsif tm = REEL_STOP_MS(i) then
            assert display(i) = SETS(s)(i)
              report "FAIL: reel " & integer'image(i + 1) & " wrong final symbol"
              severity failure;
          else
            assert display(i) = before(i)
              report "FAIL: reel " & integer'image(i + 1) & " changed unexpectedly at "
                & integer'image(tm) & " ms" severity failure;
          end if;
          assert (active(i) = '1') = expect_active
            report "FAIL: reel " & integer'image(i + 1) & " active flag wrong at "
              & integer'image(tm) & " ms" severity failure;
          if tm >= REEL_STOP_MS(i) then
            assert stopped(i) = '1' and display(i) = SETS(s)(i)
              report "FAIL: reel " & integer'image(i + 1) & " not stopped on final at "
                & integer'image(tm) & " ms" severity failure;
          end if;
        end loop;
      end loop;
      -- 12 changes per reel (3 s window / 250 ms)
      assert changes = 36 report "FAIL: expected 36 symbol changes, got "
        & integer'image(changes) severity failure;
      report "set " & integer'image(s) & ": timing, finals and hold OK";
    end loop;
    report "PASS tb_reel_controller";
    done <= true;
    wait;
  end process;
end architecture;
