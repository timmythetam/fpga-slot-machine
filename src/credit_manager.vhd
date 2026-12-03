-- credit_manager.vhd
-- Virtual credit balance. Never below 0, saturates at MAX_CREDITS.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.slot_pkg.all;

entity credit_manager is
  generic (INIT_CREDITS : natural range 0 to MAX_CREDITS := INITIAL_CREDITS);
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;
    charge     : in  std_logic;                    -- pulse: pay SPIN_COST
    award      : in  std_logic;                    -- pulse: add `amount`
    amount     : in  natural range 0 to WIN_PAYOUT;
    credits    : out credits_t;
    can_afford : out std_logic                     -- credits >= SPIN_COST
  );
end entity;

architecture rtl of credit_manager is
  signal balance : natural range 0 to MAX_CREDITS := INIT_CREDITS;
begin
  credits    <= to_unsigned(balance, credits_t'length);
  can_afford <= '1' when balance >= SPIN_COST else '0';

  process (clk)
    variable next_balance : natural range 0 to MAX_CREDITS + WIN_PAYOUT;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        balance <= INIT_CREDITS;
      else
        next_balance := balance;
        if charge = '1' and next_balance >= SPIN_COST then
          next_balance := next_balance - SPIN_COST;
        end if;
        if award = '1' then
          next_balance := next_balance + amount;
        end if;
        if next_balance > MAX_CREDITS then
          next_balance := MAX_CREDITS;
        end if;
        balance <= next_balance;
      end if;
    end if;
  end process;
end architecture;
