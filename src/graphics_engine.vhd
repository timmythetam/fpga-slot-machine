-- graphics_engine.vhd
-- Pixel shader: returns the RGB565 colour of screen pixel (x, y) for the
-- current game state. It contains the drawing primitives as hardware:
-- filled rectangles (banner, panel, reel windows), borders (screen frame,
-- reel and panel borders, separators), text (8x8 font, 1x and 2x scale)
-- and 32x32 bitmaps with a transparent key (sprite_rom).
-- The LCD driver asks only for the pixels of the rectangle it is updating,
-- so "redraw region R" = "stream shader output for R".
--
-- Pipeline: x/y -> stage 1 (layout) -> stage 2 (font + sprite ROM) ->
-- colour register. Latency 3 clocks; x/y must be held for >= 3 clocks.
--
-- Screen (128 x 160, portrait):
--   y   0- 15  red banner "SLOT MACHINE", gold rule at 16-17
--   y  22      MODE:  RIGGED / RNG
--   y  34      CREDITS:  nnnn
--   y  47- 86  three 40x40 reel windows (border turns red on a win)
--   y  92-131  result panel: 2x "WIN!/LOSE/READY/SPIN" + message line
--   y 139      gold rule, y 147 footer "B0:SPIN  B1:MODE"
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity graphics_engine is
  generic (
    CHERRY_FILE : string := "cherry_rgb565.mem";
    HEART_FILE  : string := "heart_rgb565.mem";
    SEVEN_FILE  : string := "seven_rgb565.mem"
  );
  port (
    clk     : in  std_logic;
    x       : in  natural range 0 to 127;
    y       : in  natural range 0 to 159;
    rigged  : in  std_logic;
    idle    : in  std_logic;
    credits : in  credits_t;
    reels   : in  symbol_array_t;
    result  : in  result_t;
    color   : out rgb565_t
  );
end entity;

architecture rtl of graphics_engine is
  subtype line16_t is string(1 to 16);
  subtype line5_t  is string(1 to 5);

  -- binary -> 4 BCD digits (sequential double dabble, re-runs forever)
  type digits_t is array (0 to 3) of natural range 0 to 9;
  signal digits : digits_t := (0, 0, 0, 0);

  -- stage 1
  signal s1_bg        : rgb565_t := C_BG;
  signal s1_text_on   : boolean := false;
  signal s1_fg        : rgb565_t := C_WHITE;
  signal s1_char      : natural range 0 to 127 := 32;
  signal s1_frow      : natural range 0 to 7 := 0;
  signal s1_fcol      : natural range 0 to 7 := 0;
  signal s1_sprite_on : boolean := false;
  signal s1_sym       : symbol_t := SYM_CHERRY;
  signal s1_sx, s1_sy : natural range 0 to 31 := 0;

  -- stage 2
  signal font_px      : std_logic;
  signal s2_bg        : rgb565_t := C_BG;
  signal s2_fg        : rgb565_t := C_WHITE;
  signal s2_text_px   : boolean := false;
  signal s2_sprite_on : boolean := false;
  signal sprite_color : rgb565_t;

  function in_range(v, lo, hi : natural) return boolean is
  begin
    return v >= lo and v <= hi;
  end function;

  function digit_char(d : natural) return character is
  begin
    return character'val(character'pos('0') + d);
  end function;
begin

  ---------------------------------------------------------------------------
  -- Credits to decimal digits (14-bit double dabble, 15 clocks per pass)
  ---------------------------------------------------------------------------
  process (clk)
    variable bcd   : unsigned(15 downto 0) := (others => '0');
    variable bin   : unsigned(13 downto 0) := (others => '0');
    variable step  : natural range 0 to 14 := 0;
  begin
    if rising_edge(clk) then
      if step = 0 then
        bin := credits;
        bcd := (others => '0');
        step := 14;
      else
        for d in 0 to 3 loop
          if bcd(d * 4 + 3 downto d * 4) > 4 then
            bcd(d * 4 + 3 downto d * 4) := bcd(d * 4 + 3 downto d * 4) + 3;
          end if;
        end loop;
        bcd  := bcd(14 downto 0) & bin(13);
        bin  := bin(12 downto 0) & '0';
        step := step - 1;
        if step = 0 then
          for d in 0 to 3 loop
            digits(d) <= to_integer(bcd(d * 4 + 3 downto d * 4));
          end loop;
        end if;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------
  -- Stage 1: layout
  ---------------------------------------------------------------------------
  process (clk)
    variable bg        : rgb565_t;
    variable fg        : rgb565_t;
    variable text_on   : boolean;
    variable txt       : line16_t;
    variable big       : line5_t;
    variable big_len   : natural range 0 to 5;
    variable big_x0    : natural range 0 to 127;
    variable ch        : natural range 0 to 127;
    variable col       : natural range 0 to 15;
    variable rel       : natural range 0 to 127;
    variable row_y     : natural range 0 to 159;
    variable bx, by    : natural range 0 to 159;
    variable win_glow  : boolean;
    variable cred_txt  : string(1 to 4);
    variable lead      : boolean;
  begin
    if rising_edge(clk) then
      bg      := C_BG;
      fg      := C_WHITE;
      text_on := false;
      ch      := 32;
      row_y   := 0;
      txt     := (others => ' ');
      s1_sprite_on <= false;
      win_glow := result = RES_WIN and idle = '1';

      -- banner, rules, frame -------------------------------------------------
      if y < 16 then
        bg := C_BANNER;
      elsif y < 18 then
        bg := C_GOLD;
      end if;
      if y = SEP_Y then
        bg := C_GOLD;
      end if;
      if x = 0 or x = 127 or y = 159 then
        bg := C_GOLD;
      end if;

      -- result panel -----------------------------------------------------------
      if in_range(x, PANEL_X0, PANEL_X1) and in_range(y, PANEL_Y0, PANEL_Y1) then
        if x = PANEL_X0 or x = PANEL_X1 or y = PANEL_Y0 or y = PANEL_Y1 then
          bg := C_GOLD;
        else
          bg := C_PANEL;
        end if;
      end if;

      -- reel windows -------------------------------------------------------------
      for i in 0 to 2 loop
        if in_range(x, REEL_BOX_X(i), REEL_BOX_X(i) + REEL_BOX_W - 1) and
           in_range(y, REEL_BOX_Y, REEL_BOX_Y + REEL_BOX_W - 1) then
          bx := x - REEL_BOX_X(i);
          by := y - REEL_BOX_Y;
          if bx < 2 or by < 2 or bx > REEL_BOX_W - 3 or by > REEL_BOX_W - 3 then
            if win_glow then
              bg := C_RED;
            else
              bg := C_GOLD;
            end if;
          else
            bg := C_REEL_BG;
          end if;
          if in_range(bx, SPRITE_INSET, SPRITE_INSET + 31) and
             in_range(by, SPRITE_INSET, SPRITE_INSET + 31) then
            s1_sprite_on <= true;
            s1_sym <= reels(i);
            s1_sx  <= bx - SPRITE_INSET;
            s1_sy  <= by - SPRITE_INSET;
          end if;
        end if;
      end loop;

      -- 1x text rows ---------------------------------------------------------------
      for d in 0 to 3 loop
        cred_txt(4 - d) := digit_char(digits(d));
      end loop;
      lead := true;
      for i in 1 to 3 loop                        -- blank leading zeros
        if lead and cred_txt(i) = '0' then
          cred_txt(i) := ' ';
        else
          lead := false;
        end if;
      end loop;

      if in_range(y, TITLE_Y, TITLE_Y + 7) then
        txt := "  SLOT MACHINE  "; row_y := TITLE_Y; text_on := true;
        fg := C_GOLD;
      elsif in_range(y, MODE_Y, MODE_Y + 7) then
        row_y := MODE_Y; text_on := true;
        if rigged = '1' then
          txt := " MODE:  RIGGED  ";
          if x >= 64 then fg := C_RED; end if;
        else
          txt := " MODE:  RNG     ";
          if x >= 64 then fg := C_CYAN; end if;
        end if;
      elsif in_range(y, CRED_Y, CRED_Y + 7) then
        txt := " CREDITS:  " & cred_txt & " ";
        row_y := CRED_Y; text_on := true;
        if x >= 88 then
          if credits = 0 then fg := C_RED; else fg := C_YELLOW; end if;
        end if;
      elsif in_range(y, RES2_Y, RES2_Y + 7) then
        row_y := RES2_Y; text_on := true;
        fg := C_GREY;
        if idle = '0' then
          txt := "   GOOD LUCK!   ";
        elsif credits = 0 then
          txt := "   NO CREDITS   "; fg := C_RED;
        elsif result = RES_WIN then
          txt := "  +10 CREDITS   "; fg := C_YELLOW;
        elsif result = RES_LOSE then
          txt := "   +0 CREDITS   ";
        else
          txt := "   PRESS BTN0   ";
        end if;
      elsif in_range(y, FOOT_Y, FOOT_Y + 7) then
        txt := "B0:SPIN  B1:MODE"; row_y := FOOT_Y; text_on := true;
        fg := C_GREY;
      end if;

      if text_on then
        col := x / 8;
        ch  := character'pos(txt(col + 1));
        s1_frow <= y - row_y;
        s1_fcol <= x mod 8;
      end if;

      -- 2x result word -----------------------------------------------------------
      if in_range(y, RES1_Y, RES1_Y + 15) then
        if idle = '0' then
          big := "SPIN "; big_len := 4; fg := C_ORANGE;
        elsif result = RES_WIN then
          big := "WIN! "; big_len := 4; fg := C_GOLD;
        elsif result = RES_LOSE then
          big := "LOSE "; big_len := 4; fg := C_RED;
        else
          big := "READY"; big_len := 5; fg := C_WHITE;
        end if;
        big_x0 := (128 - big_len * 16) / 2;
        if x >= big_x0 and x < big_x0 + big_len * 16 then
          rel := x - big_x0;
          ch  := character'pos(big(rel / 16 + 1));
          text_on := true;
          s1_frow <= (y - RES1_Y) / 2;
          s1_fcol <= (rel / 2) mod 8;
        end if;
      end if;

      s1_bg      <= bg;
      s1_fg      <= fg;
      s1_text_on <= text_on;
      s1_char    <= ch;
    end if;
  end process;

  ---------------------------------------------------------------------------
  -- Stage 2: font lookup + sprite ROM read
  ---------------------------------------------------------------------------
  u_font : entity work.font_rom
    port map (char_code => s1_char, row => s1_frow, col => s1_fcol,
              pixel => font_px);

  u_sprites : entity work.sprite_rom
    generic map (CHERRY_FILE => CHERRY_FILE, HEART_FILE => HEART_FILE,
                 SEVEN_FILE => SEVEN_FILE)
    port map (clk => clk, symbol => s1_sym, x => s1_sx, y => s1_sy,
              color => sprite_color);

  process (clk)
  begin
    if rising_edge(clk) then
      s2_bg        <= s1_bg;
      s2_fg        <= s1_fg;
      s2_text_px   <= s1_text_on and font_px = '1';
      s2_sprite_on <= s1_sprite_on;

      -- colour register
      if s2_sprite_on and sprite_color /= C_TRANSPARENT then
        color <= sprite_color;
      elsif s2_text_px then
        color <= s2_fg;
      else
        color <= s2_bg;
      end if;
    end if;
  end process;
end architecture;
