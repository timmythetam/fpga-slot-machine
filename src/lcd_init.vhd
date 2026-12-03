-- lcd_init.vhd
-- ST7735S initialisation sequence as a table that lcd_driver steps through.
-- Values from the Sitronix ST7735S datasheet (v1.1):
--   SWRESET 01h  then wait >= 120 ms
--   SLPOUT  11h  then wait >= 120 ms before the next sleep command
--   COLMOD  3Ah  05h = 16 bit/pixel (RGB565)
--   MADCTL  36h  memory access / orientation (MY MX MV ML RGB MH - -)
--   INVOFF  20h, NORON 13h, DISPON 29h
-- Hardware reset (RESX low >= 10 us, then 120 ms) is done by lcd_driver
-- before this table runs.
library ieee;
use ieee.std_logic_1164.all;

package lcd_init_pkg is

  type init_kind_t is (K_CMD, K_DATA, K_DELAY_MS, K_END);
  type init_entry_t is record
    kind  : init_kind_t;
    value : std_logic_vector(7 downto 0);   -- byte, or delay in ms
  end record;
  type init_table_t is array (natural range <>) of init_entry_t;

  -- ST7735S command codes used elsewhere
  constant CMD_CASET : std_logic_vector(7 downto 0) := x"2A";
  constant CMD_RASET : std_logic_vector(7 downto 0) := x"2B";
  constant CMD_RAMWR : std_logic_vector(7 downto 0) := x"2C";

  function st7735s_init(madctl : std_logic_vector(7 downto 0)) return init_table_t;

end package;

package body lcd_init_pkg is

  function st7735s_init(madctl : std_logic_vector(7 downto 0)) return init_table_t is
  begin
    return (
      (K_CMD,      x"01"),   -- SWRESET
      (K_DELAY_MS, x"96"),   -- 150 ms
      (K_CMD,      x"11"),   -- SLPOUT
      (K_DELAY_MS, x"FF"),   -- 255 ms
      (K_CMD,      x"3A"),   -- COLMOD
      (K_DATA,     x"05"),   --   16-bit RGB565
      (K_DELAY_MS, x"0A"),
      (K_CMD,      x"36"),   -- MADCTL
      (K_DATA,     madctl),
      (K_CMD,      x"20"),   -- INVOFF
      (K_CMD,      x"13"),   -- NORON
      (K_DELAY_MS, x"0A"),
      (K_CMD,      x"29"),   -- DISPON
      (K_DELAY_MS, x"64"),   -- 100 ms
      (K_END,      x"00")
    );
  end function;

end package body;
