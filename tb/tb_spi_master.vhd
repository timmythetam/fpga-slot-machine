-- tb_spi_master.vhd: SPI mode 0 framing, MSB first, DC per byte, SCK rate.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_spi_master is
end entity;

architecture sim of tb_spi_master is
  constant T : time := 8 ns;                 -- 125 MHz
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal start, is_data, busy, done_p : std_logic := '0';
  signal data : std_logic_vector(7 downto 0) := (others => '0');
  signal sck, mosi, cs_n, dc : std_logic;
  signal finished : boolean := false;

  -- receiver model
  signal rx_byte : std_logic_vector(7 downto 0);
  signal rx_dc : std_logic;
  signal rx_count : natural := 0;
begin
  clk <= not clk after T / 2 when not finished;

  dut : entity work.spi_master
    generic map (HALF_PERIOD => 5)
    port map (clk => clk, rst => rst, start => start, data => data,
              is_data => is_data, busy => busy, done => done_p,
              spi_sck => sck, spi_mosi => mosi, spi_cs_n => cs_n, spi_dc => dc);

  -- LCD side: shift in on SCK rising edge while CS low (mode 0)
  rx : process
    variable sr : std_logic_vector(7 downto 0);
    variable last_rise : time := 0 ns;
  begin
    wait until falling_edge(cs_n);
    assert sck = '0' report "FAIL: SCK not idle low at CS fall (mode 0)" severity failure;
    for i in 7 downto 0 loop
      wait until rising_edge(sck);
      if i < 7 then
        assert now - last_rise >= 80 ns
          report "FAIL: SCK period below 80 ns" severity failure;
      end if;
      last_rise := now;
      assert cs_n = '0' report "FAIL: CS rose mid-byte" severity failure;
      sr(i) := mosi;
    end loop;
    wait until rising_edge(cs_n);
    assert sck = '0' report "FAIL: SCK not low at CS rise" severity failure;
    rx_byte <= sr;
    rx_dc <= dc;
    rx_count <= rx_count + 1;
  end process;

  stim : process
    type bytes_t is array (natural range <>) of std_logic_vector(7 downto 0);
    constant BYTES : bytes_t := (x"2A", x"00", x"A5", x"5A", x"FF", x"01");
    constant DCS : std_logic_vector(0 to 5) := "011110";
  begin
    wait for 4 * T;
    rst <= '0';
    wait for 4 * T;
    assert cs_n = '1' and sck = '0' report "FAIL: idle levels" severity failure;
    for i in BYTES'range loop
      wait until falling_edge(clk);
      data <= BYTES(i);
      is_data <= DCS(i);
      start <= '1';
      wait until falling_edge(clk);
      start <= '0';
      wait until done_p = '1';
      wait for 2 * T;
      assert rx_count = i + 1 report "FAIL: byte not received" severity failure;
      assert rx_byte = BYTES(i)
        report "FAIL: byte " & integer'image(i) & " received as "
          & integer'image(to_integer(unsigned(rx_byte))) severity failure;
      assert rx_dc = DCS(i) report "FAIL: DC wrong for byte " & integer'image(i)
        severity failure;
    end loop;
    report "PASS tb_spi_master (6 bytes, mode 0, MSB first, DC ok, SCK 12.5 MHz)";
    finished <= true;
    wait;
  end process;
end architecture;
