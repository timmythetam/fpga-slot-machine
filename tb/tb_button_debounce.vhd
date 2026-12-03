-- tb_button_debounce.vhd: bounce rejection, one pulse per press, no repeat
-- while held, short glitches ignored.
library ieee;
use ieee.std_logic_1164.all;

entity tb_button_debounce is
end entity;

architecture sim of tb_button_debounce is
  constant T : time := 8 ns;
  constant DB : positive := 50;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal btn, level, press : std_logic := '0';
  signal pulses : natural := 0;
  signal done : boolean := false;
begin
  clk <= not clk after T / 2 when not done;

  dut : entity work.button_debounce
    generic map (DEBOUNCE_CYCLES => DB)
    port map (clk => clk, rst => rst, btn_in => btn,
              btn_level => level, btn_press => press);

  count : process (clk)
  begin
    if rising_edge(clk) and press = '1' then
      pulses <= pulses + 1;
    end if;
  end process;

  stim : process
    procedure bounce is
    begin
      for i in 1 to 6 loop
        btn <= '1'; wait for 7 * T;
        btn <= '0'; wait for 5 * T;
      end loop;
    end procedure;
  begin
    wait for 5 * T;
    rst <= '0';

    -- 1. glitch shorter than the debounce window: ignored
    btn <= '1'; wait for 20 * T; btn <= '0';
    wait for 200 * T;
    assert pulses = 0 report "FAIL: short glitch produced a press" severity failure;

    -- 2. bouncy press, then held for a long time: exactly one pulse
    bounce;
    btn <= '1';
    wait for 2000 * T;
    assert pulses = 1 report "FAIL: expected 1 pulse after bouncy press, got "
      & integer'image(pulses) severity failure;
    assert level = '1' report "FAIL: level not high while held" severity failure;

    -- 3. bouncy release: no pulse
    bounce;
    btn <= '0';
    wait for 500 * T;
    assert pulses = 1 report "FAIL: release produced a pulse" severity failure;
    assert level = '0' report "FAIL: level not low after release" severity failure;

    -- 4. second press: second pulse
    btn <= '1'; wait for 500 * T; btn <= '0'; wait for 500 * T;
    assert pulses = 2 report "FAIL: second press not detected" severity failure;

    report "PASS tb_button_debounce";
    done <= true;
    wait;
  end process;
end architecture;
