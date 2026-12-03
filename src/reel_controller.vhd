-- reel_controller.vhd
-- One reel. On `start` it latches its predetermined final symbol and runs
-- its own millisecond counter:
--   t = START_MS            : begins changing (first change immediately)
--   every CHANGE_MS after   : shows the next symbol
--   t = STOP_MS             : shows final_symbol and stops for good
-- The final symbol is only ever copied to the display, never modified.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity reel_controller is
  generic (
    START_MS    : natural  := 0;
    STOP_MS     : positive := 3000;
    CHANGE_MS   : positive := 250;
    INIT_SYMBOL : symbol_t := SYM_CHERRY
  );
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;
    tick_ms      : in  std_logic;   -- 1 ms clock enable
    start        : in  std_logic;   -- one-cycle pulse: spin begins
    final_symbol : in  symbol_t;    -- sampled on start
    display      : out symbol_t;    -- symbol currently shown
    active       : out std_logic;   -- '1' while changing
    stopped      : out std_logic    -- '1' when idle / finished
  );
end entity;

architecture rtl of reel_controller is
  signal final_reg   : symbol_t := INIT_SYMBOL;
  signal display_reg : symbol_t := INIT_SYMBOL;
  signal elapsed     : natural range 0 to STOP_MS := 0;
  signal phase       : natural range 0 to CHANGE_MS - 1 := 0;
  signal running     : std_logic := '0';   -- counting this spin
  signal changing    : std_logic := '0';   -- between START_MS and STOP_MS
begin
  display <= display_reg;
  active  <= changing;
  stopped <= not running;

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        final_reg   <= INIT_SYMBOL;
        display_reg <= INIT_SYMBOL;
        elapsed     <= 0;
        phase       <= 0;
        running     <= '0';
        changing    <= '0';
      elsif start = '1' then
        final_reg <= final_symbol;
        elapsed   <= 0;
        phase     <= 0;
        running   <= '1';
        changing  <= '0';
      elsif running = '1' and tick_ms = '1' then
        if elapsed = STOP_MS then
          display_reg <= final_reg;          -- reveal predetermined result
          changing    <= '0';
          running     <= '0';
        else
          if elapsed = START_MS then
            changing    <= '1';
            display_reg <= next_symbol(display_reg);
            phase       <= 1 mod CHANGE_MS;
          elsif changing = '1' then
            if phase = 0 then
              display_reg <= next_symbol(display_reg);
            end if;
            phase <= (phase + 1) mod CHANGE_MS;
          end if;
          elapsed <= elapsed + 1;
        end if;
      end if;
    end if;
  end process;
end architecture;
