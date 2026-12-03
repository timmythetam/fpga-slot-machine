-- slot_machine_controller.vhd
-- Game FSM:
--   IDLE      wait for SPIN; needs >= 1 credit; charges the credit
--   GENERATE  draws all three final symbols from the PRNG (rejection
--             sampling). RIGGED: one symbol copied to all reels (always a
--             win). RNG: one independent symbol per reel.
--   START     one-cycle start pulse to the three reel controllers
--   SPINNING  reels reveal the stored result on their own timetable
--   EVALUATE  compare symbols, award payout, latch WIN/LOSE, back to IDLE
-- The final symbols are fixed before START and never change afterwards.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity slot_machine_controller is
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;
    spin_req      : in  std_logic;        -- BTN1 press pulse
    rigged        : in  std_logic;
    can_afford    : in  std_logic;
    rnd_symbol    : in  symbol_t;         -- from prng
    rnd_valid     : in  std_logic;
    reels_stopped : in  std_logic;        -- all three reels finished
    win           : in  std_logic;        -- from payout_calculator
    idle          : out std_logic;
    charge        : out std_logic;        -- pulse to credit_manager
    award         : out std_logic;        -- pulse to credit_manager
    reel_start    : out std_logic;        -- pulse to reel controllers
    final_symbols : out symbol_array_t;
    result        : out result_t
  );
end entity;

architecture rtl of slot_machine_controller is
  type state_t is (S_IDLE, S_GENERATE, S_START, S_SPINNING, S_EVALUATE);
  signal state      : state_t := S_IDLE;
  signal reel_index : natural range 0 to 2 := 0;
  signal finals     : symbol_array_t := (SYM_CHERRY, SYM_HEART, SYM_SEVEN);
  signal result_reg : result_t := RES_NONE;
begin
  idle          <= '1' when state = S_IDLE else '0';
  reel_start    <= '1' when state = S_START else '0';
  final_symbols <= finals;
  result        <= result_reg;

  process (clk)
  begin
    if rising_edge(clk) then
      charge <= '0';
      award  <= '0';
      if rst = '1' then
        state      <= S_IDLE;
        reel_index <= 0;
        finals     <= (SYM_CHERRY, SYM_HEART, SYM_SEVEN);
        result_reg <= RES_NONE;
      else
        case state is
          when S_IDLE =>
            if spin_req = '1' and can_afford = '1' then
              charge     <= '1';
              reel_index <= 0;
              result_reg <= RES_NONE;
              state      <= S_GENERATE;
            end if;

          when S_GENERATE =>
            if rnd_valid = '1' then
              if rigged = '1' then
                finals <= (others => rnd_symbol);
                state  <= S_START;
              else
                finals(reel_index) <= rnd_symbol;
                if reel_index = 2 then
                  state <= S_START;
                else
                  reel_index <= reel_index + 1;
                end if;
              end if;
            end if;

          when S_START =>
            state <= S_SPINNING;

          when S_SPINNING =>
            if reels_stopped = '1' then
              state <= S_EVALUATE;
            end if;

          when S_EVALUATE =>
            if win = '1' then
              award      <= '1';
              result_reg <= RES_WIN;
            else
              result_reg <= RES_LOSE;
            end if;
            state <= S_IDLE;
        end case;
      end if;
    end if;
  end process;
end architecture;
