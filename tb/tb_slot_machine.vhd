-- tb_slot_machine.vhd
-- Game-level test of slot_game (shortened reel timetable so thousands of
-- spins fit in simulation; the real timetable is checked in
-- tb_reel_controller and tb_top_level).
--   * reset state: 100 credits, RNG mode, idle
--   * each spin costs 1 credit; win pays 10; balance tracked exactly
--   * SPIN and MODE presses during a spin are ignored
--   * the stored final symbols never change during a spin and are what the
--     reels show at the end
--   * RIGGED: every spin wins, all three winning symbols appear
--   * RNG: valid symbols, win rate close to 1/9, losses do happen
--   * 0 credits: SPIN does nothing
--   * reset restores 100 credits
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity tb_slot_machine is
end entity;

architecture sim of tb_slot_machine is
  constant T : time := 8 ns;
  constant SHORT_START : ms_array_t := (0, 4, 8);
  constant SHORT_STOP  : ms_array_t := (12, 16, 20);

  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal tick : std_logic := '0';
  signal spin, mode : std_logic := '0';
  signal rigged, idle : std_logic;
  signal credits : credits_t;
  signal reels, finals : symbol_array_t;
  signal result : result_t;
  signal payout : natural range 0 to WIN_PAYOUT;

  -- second instance that starts with no credits
  signal spin0 : std_logic := '0';
  signal idle0 : std_logic;
  signal credits0 : credits_t;

  signal finished : boolean := false;
begin
  clk <= not clk after T / 2 when not finished;

  -- 1 "ms" tick every 4 clocks
  process (clk)
    variable n : natural := 0;
  begin
    if rising_edge(clk) then
      n := (n + 1) mod 4;
      tick <= '1' when n = 0 else '0';
    end if;
  end process;

  dut : entity work.slot_game
    generic map (START_MS => SHORT_START, STOP_MS => SHORT_STOP, CHANGE_MS => 2)
    port map (clk => clk, rst => rst, tick_ms => tick, spin_press => spin,
              mode_press => mode, rigged => rigged, idle => idle,
              credits => credits, reel_display => reels,
              final_symbols => finals, result => result, payout => payout);

  dut_broke : entity work.slot_game
    generic map (START_MS => SHORT_START, STOP_MS => SHORT_STOP, CHANGE_MS => 2,
                 INIT_CREDITS => 0)
    port map (clk => clk, rst => rst, tick_ms => tick, spin_press => spin0,
              mode_press => '0', rigged => open, idle => idle0,
              credits => credits0, reel_display => open,
              final_symbols => open, result => open, payout => open);

  stim : process
    alias reel_start is <<signal .tb_slot_machine.dut.reel_start : std_logic>>;
    variable expected : integer := INITIAL_CREDITS;
    variable wins, spins : natural := 0;
    variable seen : std_logic_vector(0 to 2);
    variable stored : symbol_array_t;
    variable rate : real;

    procedure press(signal b : out std_logic) is
    begin
      wait until falling_edge(clk);
      b <= '1';
      wait until falling_edge(clk);
      b <= '0';
    end procedure;

    -- One full spin with all checks. Returns through `wins`/`expected`.
    procedure do_spin(check_rigged : boolean) is
    begin
      assert idle = '1' report "FAIL: not idle before spin" severity failure;
      press(spin);
      wait until falling_edge(clk);
      expected := expected - 1;
      assert to_integer(credits) = expected
        report "FAIL: credit not deducted at spin start" severity failure;
      assert idle = '0' report "FAIL: spin did not start" severity failure;
      -- wait until the result is generated (reel start pulse), remember it
      -- (in RIGGED mode the pulse can already be high at this point)
      if reel_start /= '1' then
        wait until reel_start = '1';
      end if;
      wait until falling_edge(clk);
      stored := finals;
      for i in 0 to 2 loop
        assert stored(i) /= "11" report "FAIL: invalid symbol generated" severity failure;
      end loop;
      -- try to disturb the spin
      press(spin);
      press(mode);
      while idle = '0' loop
        wait until falling_edge(clk);
        assert finals = stored report "FAIL: final symbols changed during spin" severity failure;
      end loop;
      wait until falling_edge(clk);
      assert reels = stored report "FAIL: reels do not show the stored result" severity failure;
      if stored(0) = stored(1) and stored(1) = stored(2) then
        assert result = RES_WIN and payout = 10 report "FAIL: win not reported" severity failure;
        expected := expected + WIN_PAYOUT;
        wins := wins + 1;
      else
        assert result = RES_LOSE and payout = 0 report "FAIL: loss not reported" severity failure;
        assert not check_rigged report "FAIL: RIGGED mode produced a loss" severity failure;
      end if;
      assert to_integer(credits) = expected
        report "FAIL: balance " & integer'image(to_integer(credits)) & " expected "
          & integer'image(expected) severity failure;
      spins := spins + 1;
    end procedure;
  begin
    wait for 5 * T;
    rst <= '0';
    wait for 5 * T;
    assert to_integer(credits) = 100 and idle = '1' and rigged = '0' and result = RES_NONE
      report "FAIL: reset state" severity failure;

    -- RNG mode -------------------------------------------------------------
    for n in 1 to 2700 loop
      do_spin(false);
      wait for 3 * T;
      assert rigged = '0' report "FAIL: mode changed by press during spin" severity failure;
    end loop;
    rate := real(wins) / real(spins);
    report "RNG: " & integer'image(wins) & " wins / " & integer'image(spins)
      & " spins = " & integer'image(integer(rate * 10000.0)) & " /10000 (theory 1111)";
    assert rate > 0.09 and rate < 0.133
      report "FAIL: RNG win rate far from 1/9" severity failure;
    assert wins < spins report "FAIL: RNG mode never loses" severity failure;

    -- RIGGED mode ------------------------------------------------------------
    press(mode);
    wait for 2 * T;
    assert rigged = '1' report "FAIL: mode toggle while idle" severity failure;
    wins := 0; spins := 0; seen := "000";
    for n in 1 to 600 loop
      do_spin(true);
      seen(to_integer(finals(0))) := '1';
      wait for 3 * T;
    end loop;
    assert wins = spins report "FAIL: RIGGED mode lost a spin" severity failure;
    assert seen = "111" report "FAIL: RIGGED mode did not use all three symbols" severity failure;
    report "RIGGED: " & integer'image(wins) & " wins / " & integer'image(spins)
      & " spins (cherry, heart and seven all seen)";

    -- zero credits -------------------------------------------------------------
    assert to_integer(credits0) = 0 and idle0 = '1' report "FAIL: broke instance state" severity failure;
    press(spin0);
    wait for 5 * T;
    assert idle0 = '1' and to_integer(credits0) = 0
      report "FAIL: spin accepted with 0 credits" severity failure;
    report "0 credits: spin refused, balance stays 0";

    -- reset in the middle of a spin -------------------------------------------
    press(spin);
    wait for 20 * T;
    assert idle = '0' report "FAIL: spin did not start before reset" severity failure;
    rst <= '1'; wait for 2 * T; rst <= '0';
    wait for 2 * T;
    assert to_integer(credits) = 100 and idle = '1' and rigged = '0'
      report "FAIL: reset did not restore 100 credits / idle / RNG" severity failure;

    report "PASS tb_slot_machine";
    finished <= true;
    wait;
  end process;
end architecture;
