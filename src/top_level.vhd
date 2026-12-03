-- top_level.vhd
-- FPGA slot machine for the Digilent Zybo Z7-10 (PL only, no PS software).
--   BTN0 = SPIN, BTN1 = MODE (RIGGED <-> RNG)
--   Hold BTN0 + BTN1 together for 2 s = game reset (credits back to 100)
--   LD0 = RIGGED mode, LD1 = spinning, LD2 = last spin won, LD3 = no credits
--   1.8" 128x160 ST7735S SPI LCD on Pmod JC (see constraints/zybo_z7_10.xdc)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity top_level is
  generic (
    CLK_PER_MS      : positive := 125_000;     -- 125 MHz sysclk
    DEBOUNCE_CYCLES : positive := 2_500_000;   -- 20 ms
    SPI_HALF        : positive := 5;           -- 12.5 MHz SCK
    RESET_HOLD_MS   : positive := 2000;
    LCD_MADCTL      : std_logic_vector(7 downto 0) := x"C8";
    LCD_COL_OFFSET  : natural := 0;
    LCD_ROW_OFFSET  : natural := 0;
    START_MS        : ms_array_t := REEL_START_MS;
    STOP_MS         : ms_array_t := REEL_STOP_MS;
    CHANGE_MS       : positive   := SYMBOL_CHANGE_MS;
    CHERRY_FILE     : string := "cherry_rgb565.mem";
    HEART_FILE      : string := "heart_rgb565.mem";
    SEVEN_FILE      : string := "seven_rgb565.mem"
  );
  port (
    sysclk    : in  std_logic;
    btn       : in  std_logic_vector(1 downto 0);
    led       : out std_logic_vector(3 downto 0);
    lcd_sck   : out std_logic;
    lcd_mosi  : out std_logic;
    lcd_cs_n  : out std_logic;
    lcd_dc    : out std_logic;
    lcd_rst_n : out std_logic
  );
end entity;

architecture rtl of top_level is
  -- power-on reset: 16 clocks after configuration
  signal por_shift : std_logic_vector(15 downto 0) := (others => '1');
  signal por       : std_logic;

  signal tick_ms : std_logic;
  signal spin_level, spin_press, mode_level, mode_press : std_logic;

  -- both-buttons-held game reset
  signal hold_ms   : natural range 0 to RESET_HOLD_MS := 0;
  signal game_rst  : std_logic := '0';
  signal game_rst_combined : std_logic;

  -- game state
  signal rigged, idle : std_logic;
  signal credits      : credits_t;
  signal reels        : symbol_array_t;
  signal result       : result_t;

  -- display
  signal lcd_req, lcd_ready, lcd_done : std_logic;
  signal rx0, rx1 : natural range 0 to 127;
  signal ry0, ry1 : natural range 0 to 159;
  signal pix_x    : natural range 0 to 127;
  signal pix_y    : natural range 0 to 159;
  signal pix_color : rgb565_t;
begin
  ---------------------------------------------------------------------------
  -- Reset
  ---------------------------------------------------------------------------
  process (sysclk)
  begin
    if rising_edge(sysclk) then
      por_shift <= por_shift(14 downto 0) & '0';
    end if;
  end process;
  por <= por_shift(15);

  process (sysclk)
  begin
    if rising_edge(sysclk) then
      game_rst <= '0';
      if spin_level = '1' and mode_level = '1' then
        if tick_ms = '1' and hold_ms /= RESET_HOLD_MS then
          hold_ms <= hold_ms + 1;
          if hold_ms = RESET_HOLD_MS - 1 then
            game_rst <= '1';
          end if;
        end if;
      else
        hold_ms <= 0;
      end if;
    end if;
  end process;
  game_rst_combined <= por or game_rst;

  ---------------------------------------------------------------------------
  -- Inputs
  ---------------------------------------------------------------------------
  u_tick : entity work.clock_enable
    generic map (DIVIDE => CLK_PER_MS)
    port map (clk => sysclk, rst => por, tick => tick_ms);

  u_btn_spin : entity work.button_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => sysclk, rst => por, btn_in => btn(0),
              btn_level => spin_level, btn_press => spin_press);

  u_btn_mode : entity work.button_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => sysclk, rst => por, btn_in => btn(1),
              btn_level => mode_level, btn_press => mode_press);

  ---------------------------------------------------------------------------
  -- Game
  ---------------------------------------------------------------------------
  u_game : entity work.slot_game
    generic map (START_MS => START_MS, STOP_MS => STOP_MS,
                 CHANGE_MS => CHANGE_MS)
    port map (clk => sysclk, rst => game_rst_combined, tick_ms => tick_ms,
              spin_press => spin_press, mode_press => mode_press,
              rigged => rigged, idle => idle, credits => credits,
              reel_display => reels, final_symbols => open,
              result => result, payout => open);

  led(0) <= rigged;
  led(1) <= not idle;
  led(2) <= '1' when result = RES_WIN else '0';
  led(3) <= '1' when credits = 0 else '0';

  ---------------------------------------------------------------------------
  -- Display
  ---------------------------------------------------------------------------
  u_dispman : entity work.display_manager
    port map (clk => sysclk, rst => por, rigged => rigged, idle => idle,
              credits => credits, reels => reels, result => result,
              lcd_ready => lcd_ready, lcd_done => lcd_done, req => lcd_req,
              x0 => rx0, x1 => rx1, y0 => ry0, y1 => ry1);

  u_gfx : entity work.graphics_engine
    generic map (CHERRY_FILE => CHERRY_FILE, HEART_FILE => HEART_FILE,
                 SEVEN_FILE => SEVEN_FILE)
    port map (clk => sysclk, x => pix_x, y => pix_y, rigged => rigged,
              idle => idle, credits => credits, reels => reels,
              result => result, color => pix_color);

  u_lcd : entity work.lcd_driver
    generic map (CLK_PER_MS => CLK_PER_MS, SPI_HALF => SPI_HALF,
                 PIXEL_LATENCY => 4, COL_OFFSET => LCD_COL_OFFSET,
                 ROW_OFFSET => LCD_ROW_OFFSET, MADCTL => LCD_MADCTL)
    port map (clk => sysclk, rst => por, req => lcd_req,
              x0 => rx0, x1 => rx1, y0 => ry0, y1 => ry1,
              ready => lcd_ready, done => lcd_done,
              pix_x => pix_x, pix_y => pix_y, pix_color => pix_color,
              lcd_rst_n => lcd_rst_n, spi_sck => lcd_sck,
              spi_mosi => lcd_mosi, spi_cs_n => lcd_cs_n, spi_dc => lcd_dc);
end architecture;
