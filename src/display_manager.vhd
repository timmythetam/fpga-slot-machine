-- display_manager.vhd
-- Decides WHAT to redraw. After LCD init it draws the full screen once.
-- Afterwards it keeps a copy of the value each screen region was last drawn
-- with; when the live value differs, that region (and only that region) is
-- sent to lcd_driver. Reels have the highest priority.
--   region      rectangle             redrawn when
--   reel i      40x40 window          its symbol or the win highlight changes
--   result      result panel          spin state / result / zero credits change
--   credits     credits text row      balance changes
--   mode        mode text row         mode changes
-- If a value changes while its region is being sent, the stored copy no
-- longer matches and the region is simply sent again.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity display_manager is
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;
    -- game state
    rigged    : in  std_logic;
    idle      : in  std_logic;
    credits   : in  credits_t;
    reels     : in  symbol_array_t;
    result    : in  result_t;
    -- lcd_driver request interface
    lcd_ready : in  std_logic;
    lcd_done  : in  std_logic;
    req       : out std_logic;
    x0, x1    : out natural range 0 to 127;
    y0, y1    : out natural range 0 to 159
  );
end entity;

architecture rtl of display_manager is
  subtype res_code_t is std_logic_vector(3 downto 0);
  type reel_code_t is array (0 to 2) of std_logic_vector(2 downto 0);

  function res_code(idle_i : std_logic; r : result_t; zero : boolean) return res_code_t is
    variable c : res_code_t := (others => '0');
  begin
    c(0) := idle_i;
    if r = RES_WIN  then c(1) := '1'; end if;
    if r = RES_LOSE then c(2) := '1'; end if;
    if zero then c(3) := '1'; end if;
    return c;
  end function;

  type state_t is (S_WAIT_INIT, S_PICK, S_BUSY);
  signal state : state_t := S_WAIT_INIT;

  -- live values
  signal live_reel : reel_code_t;
  signal live_res  : res_code_t;
  signal win_glow  : std_logic;

  -- values the screen currently shows
  signal shown_mode : std_logic := '0';
  signal shown_cred : credits_t := (others => '0');
  signal shown_reel : reel_code_t := (others => (others => '0'));
  signal shown_res  : res_code_t := (others => '0');
begin
  win_glow <= '1' when result = RES_WIN and idle = '1' else '0';
  g_live : for i in 0 to 2 generate
    live_reel(i) <= std_logic_vector(reels(i)) & win_glow;
  end generate;
  live_res <= res_code(idle, result, credits = 0);

  process (clk)
    procedure request(rx0, rx1 : natural; ry0, ry1 : natural) is
    begin
      x0 <= rx0; x1 <= rx1; y0 <= ry0; y1 <= ry1;
      req   <= '1';
      state <= S_BUSY;
    end procedure;
  begin
    if rising_edge(clk) then
      req <= '0';
      if rst = '1' then
        state <= S_WAIT_INIT;
      else
        case state is
          when S_WAIT_INIT =>                       -- first full-screen draw
            if lcd_ready = '1' then
              shown_mode <= rigged;
              shown_cred <= credits;
              shown_reel <= live_reel;
              shown_res  <= live_res;
              request(0, SCREEN_W - 1, 0, SCREEN_H - 1);
            end if;

          when S_PICK =>
            if lcd_ready = '1' then
              if live_reel(0) /= shown_reel(0) then
                shown_reel(0) <= live_reel(0);
                request(REEL_BOX_X(0), REEL_BOX_X(0) + REEL_BOX_W - 1,
                        REEL_BOX_Y, REEL_BOX_Y + REEL_BOX_W - 1);
              elsif live_reel(1) /= shown_reel(1) then
                shown_reel(1) <= live_reel(1);
                request(REEL_BOX_X(1), REEL_BOX_X(1) + REEL_BOX_W - 1,
                        REEL_BOX_Y, REEL_BOX_Y + REEL_BOX_W - 1);
              elsif live_reel(2) /= shown_reel(2) then
                shown_reel(2) <= live_reel(2);
                request(REEL_BOX_X(2), REEL_BOX_X(2) + REEL_BOX_W - 1,
                        REEL_BOX_Y, REEL_BOX_Y + REEL_BOX_W - 1);
              elsif live_res /= shown_res then
                shown_res <= live_res;
                request(PANEL_X0, PANEL_X1, PANEL_Y0, PANEL_Y1);
              elsif credits /= shown_cred then
                shown_cred <= credits;
                request(1, SCREEN_W - 2, CRED_Y, CRED_Y + 7);
              elsif rigged /= shown_mode then
                shown_mode <= rigged;
                request(1, SCREEN_W - 2, MODE_Y, MODE_Y + 7);
              end if;
            end if;

          when S_BUSY =>
            if lcd_done = '1' then
              state <= S_PICK;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
