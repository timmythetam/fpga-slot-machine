-- prng.vhd
-- Free-running 32-bit xorshift PRNG (Marsaglia, shifts 13/17/5).
-- xorshift is a linear-feedback shift register over GF(2) with full period
-- 2^32 - 1. It advances every clock, so the value sampled at a button press
-- depends on human timing. NOT cryptographically secure.
--
-- symbol / symbol_valid implement rejection sampling: the top two bits give
-- 0, 1, 2 or 3; value 3 is rejected, so 0/1/2 are equally likely (no
-- modulo bias). The consumer simply waits for symbol_valid.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity prng is
  generic (SEED : std_logic_vector(31 downto 0) := x"2545F491");  -- non-zero
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;
    value        : out std_logic_vector(31 downto 0);
    symbol       : out symbol_t;
    symbol_valid : out std_logic
  );
end entity;

architecture rtl of prng is
  signal state : std_logic_vector(31 downto 0) := SEED;

  function xorshift32(x_in : std_logic_vector(31 downto 0)) return std_logic_vector is
    variable x : unsigned(31 downto 0) := unsigned(x_in);
  begin
    x := x xor shift_left(x, 13);
    x := x xor shift_right(x, 17);
    x := x xor shift_left(x, 5);
    return std_logic_vector(x);
  end function;
begin
  value        <= state;
  symbol       <= unsigned(state(31 downto 30));
  symbol_valid <= '0' when state(31 downto 30) = "11" else '1';

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= SEED;
      else
        state <= xorshift32(state);
      end if;
    end if;
  end process;
end architecture;
