-- sprite_rom.vhd
-- Three 32x32 RGB565 sprites (cherry, heart, seven) in one synchronous ROM
-- (3 x 1024 x 16 bit = 48 Kbit -> block RAM). Contents are read at
-- elaboration from the .mem files written by tools/convert_sprites.py:
-- one 4-digit hex word per line, row-major, 1024 lines per file.
-- Pixels equal to C_TRANSPARENT (F81F) are transparent.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.slot_pkg.all;

entity sprite_rom is
  generic (
    CHERRY_FILE : string := "cherry_rgb565.mem";
    HEART_FILE  : string := "heart_rgb565.mem";
    SEVEN_FILE  : string := "seven_rgb565.mem"
  );
  port (
    clk    : in  std_logic;
    symbol : in  symbol_t;                 -- which sprite
    x, y   : in  natural range 0 to 31;    -- pixel inside the sprite
    color  : out rgb565_t                  -- valid one clock later
  );
end entity;

architecture rtl of sprite_rom is
  type rom_t is array (natural range <>) of rgb565_t;

  -- Read one 1024-word sprite file (plain textio, accepted by Vivado synth).
  impure function load_sprite(file_name : string) return rom_t is
    file     f   : text open read_mode is file_name;
    variable l   : line;
    variable rom : rom_t(0 to 1023);
  begin
    for i in rom'range loop
      readline(f, l);
      hread(l, rom(i));
    end loop;
    return rom;
  end function;

  constant ROM : rom_t(0 to 3 * 1024 - 1) :=
    load_sprite(CHERRY_FILE) & load_sprite(HEART_FILE) & load_sprite(SEVEN_FILE);
begin
  process (clk)
    variable sym : natural range 0 to 3;
  begin
    if rising_edge(clk) then
      sym := to_integer(symbol);
      if sym > 2 then
        sym := 0;
      end if;
      color <= ROM(sym * 1024 + y * 32 + x);
    end if;
  end process;
end architecture;
