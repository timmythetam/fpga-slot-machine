-- slot_game.vhd
-- All game logic, no display: mode, PRNG, FSM, three reels, payout, credits.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity slot_game is
  generic (
    START_MS  : ms_array_t := REEL_START_MS;
    STOP_MS   : ms_array_t := REEL_STOP_MS;
    CHANGE_MS : positive   := SYMBOL_CHANGE_MS;
    INIT_CREDITS : natural := INITIAL_CREDITS
  );
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;
    tick_ms       : in  std_logic;
    spin_press    : in  std_logic;
    mode_press    : in  std_logic;
    rigged        : out std_logic;
    idle          : out std_logic;
    credits       : out credits_t;
    reel_display  : out symbol_array_t;   -- what the LCD should show
    final_symbols : out symbol_array_t;   -- stored result (for tests)
    result        : out result_t;
    payout        : out natural range 0 to WIN_PAYOUT
  );
end entity;

architecture rtl of slot_game is
  constant INIT_SYMBOLS : symbol_array_t := (SYM_CHERRY, SYM_HEART, SYM_SEVEN);

  signal rigged_i, idle_i, can_afford : std_logic;
  signal charge, award, reel_start    : std_logic;
  signal rnd_symbol                   : symbol_t;
  signal rnd_valid, win               : std_logic;
  signal finals                       : symbol_array_t;
  signal stopped                      : std_logic_vector(0 to 2);
  signal payout_i                     : natural range 0 to WIN_PAYOUT;
begin
  rigged        <= rigged_i;
  idle          <= idle_i;
  final_symbols <= finals;
  payout        <= payout_i;

  u_mode : entity work.mode_controller
    port map (clk => clk, rst => rst, toggle_req => mode_press,
              idle => idle_i, rigged => rigged_i);

  -- The PRNG is not reset with the game so a game reset does not replay
  -- the same sequence.
  u_prng : entity work.prng
    port map (clk => clk, rst => '0', value => open,
              symbol => rnd_symbol, symbol_valid => rnd_valid);

  u_fsm : entity work.slot_machine_controller
    port map (clk => clk, rst => rst, spin_req => spin_press,
              rigged => rigged_i, can_afford => can_afford,
              rnd_symbol => rnd_symbol, rnd_valid => rnd_valid,
              reels_stopped => stopped(0) and stopped(1) and stopped(2),
              win => win, idle => idle_i, charge => charge, award => award,
              reel_start => reel_start, final_symbols => finals,
              result => result);

  g_reels : for i in 0 to 2 generate
    u_reel : entity work.reel_controller
      generic map (START_MS => START_MS(i), STOP_MS => STOP_MS(i),
                   CHANGE_MS => CHANGE_MS, INIT_SYMBOL => INIT_SYMBOLS(i))
      port map (clk => clk, rst => rst, tick_ms => tick_ms,
                start => reel_start, final_symbol => finals(i),
                display => reel_display(i), active => open,
                stopped => stopped(i));
  end generate;

  u_payout : entity work.payout_calculator
    port map (symbols => finals, win => win, payout => payout_i);

  u_credits : entity work.credit_manager
    generic map (INIT_CREDITS => INIT_CREDITS)
    port map (clk => clk, rst => rst, charge => charge, award => award,
              amount => payout_i, credits => credits,
              can_afford => can_afford);
end architecture;
