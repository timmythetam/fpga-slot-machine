-- slot_pkg.vhd
-- Shared types, game constants, timing constants and RGB565 palette.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package slot_pkg is

  ---------------------------------------------------------------------------
  -- Symbols
  ---------------------------------------------------------------------------
  subtype symbol_t is unsigned(1 downto 0);
  constant SYM_CHERRY : symbol_t := "00";
  constant SYM_HEART  : symbol_t := "01";
  constant SYM_SEVEN  : symbol_t := "10";
  -- "11" is never a valid symbol (rejected by the PRNG sampler).

  type symbol_array_t is array (0 to 2) of symbol_t;

  -- Cherry -> Heart -> Seven -> Cherry (used while a reel is changing)
  function next_symbol(s : symbol_t) return symbol_t;

  ---------------------------------------------------------------------------
  -- Credits
  ---------------------------------------------------------------------------
  subtype credits_t is unsigned(13 downto 0);   -- 0 .. 16383, capped below
  constant INITIAL_CREDITS : natural := 100;
  constant MAX_CREDITS     : natural := 9999;    -- 4 display digits
  constant SPIN_COST       : natural := 1;
  constant WIN_PAYOUT      : natural := 10;

  type result_t is (RES_NONE, RES_WIN, RES_LOSE);

  ---------------------------------------------------------------------------
  -- Reel timing (milliseconds after the spin starts). Change here.
  ---------------------------------------------------------------------------
  type ms_array_t is array (0 to 2) of natural;
  constant REEL_START_MS    : ms_array_t := (0, 1000, 2000);
  constant REEL_STOP_MS     : ms_array_t := (3000, 4000, 5000);
  constant SYMBOL_CHANGE_MS : natural    := 250;

  ---------------------------------------------------------------------------
  -- RGB565 palette
  ---------------------------------------------------------------------------
  subtype rgb565_t is std_logic_vector(15 downto 0);
  constant C_BLACK      : rgb565_t := x"0000";
  constant C_BG         : rgb565_t := x"1082";  -- very dark blue-grey
  constant C_PANEL      : rgb565_t := x"2104";  -- slightly lighter panel
  constant C_BANNER     : rgb565_t := x"7800";  -- dark red title banner
  constant C_GOLD       : rgb565_t := x"FE40";
  constant C_YELLOW     : rgb565_t := x"FFE0";
  constant C_ORANGE     : rgb565_t := x"FC00";
  constant C_RED        : rgb565_t := x"D8A2";
  constant C_WHITE      : rgb565_t := x"FFFF";
  constant C_GREY       : rgb565_t := x"8410";
  constant C_CYAN       : rgb565_t := x"065F";
  constant C_GREEN      : rgb565_t := x"07E0";
  constant C_REEL_BG    : rgb565_t := x"F77B";  -- cream reel window
  -- Sprite pixels equal to this key are transparent (see convert_sprites.py)
  constant C_TRANSPARENT : rgb565_t := x"F81F";

  ---------------------------------------------------------------------------
  -- Screen geometry (portrait 128 x 160)
  ---------------------------------------------------------------------------
  constant SCREEN_W : natural := 128;
  constant SCREEN_H : natural := 160;

  -- Text rows (8 px tall, 16 columns of 8 px)
  constant TITLE_Y  : natural := 4;     -- on the red banner (y 0..15)
  constant MODE_Y   : natural := 22;
  constant CRED_Y   : natural := 34;
  constant RES1_Y   : natural := 97;    -- 2x text, 16 px tall
  constant RES2_Y   : natural := 117;
  constant FOOT_Y   : natural := 147;
  constant SEP_Y    : natural := 139;   -- gold separator above footer

  -- Reels: 40x40 boxes, 2 px gold border, 32x32 sprite inset by 4 px
  constant REEL_BOX_Y : natural := 47;
  constant REEL_BOX_W : natural := 40;
  type x_array_t is array (0 to 2) of natural;
  constant REEL_BOX_X : x_array_t := (2, 44, 86);
  constant SPRITE_INSET : natural := 4;

  -- Result panel (1 px gold border)
  constant PANEL_X0 : natural := 4;
  constant PANEL_X1 : natural := 123;
  constant PANEL_Y0 : natural := 92;
  constant PANEL_Y1 : natural := 131;

end package;

package body slot_pkg is

  function next_symbol(s : symbol_t) return symbol_t is
  begin
    case s is
      when SYM_CHERRY => return SYM_HEART;
      when SYM_HEART  => return SYM_SEVEN;
      when others     => return SYM_CHERRY;
    end case;
  end function;

end package body;
