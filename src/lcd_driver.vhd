-- lcd_driver.vhd
-- ST7735S driver:
--   1. Hardware reset: RESX low 1 ms, high, wait 120 ms.
--   2. Runs the lcd_init_pkg table.
--   3. Then serves rectangle writes: on `req` it sends CASET / RASET / RAMWR
--      for (x0,y0)-(x1,y1) and streams one RGB565 pixel per position, row
--      by row. For each pixel it presents pix_x/pix_y, waits PIXEL_LATENCY
--      cycles for the graphics pipeline, then sends pix_color high byte
--      first. Only the requested rectangle is transmitted (partial update).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.lcd_init_pkg.all;

entity lcd_driver is
  generic (
    CLK_PER_MS     : positive := 125_000;
    SPI_HALF       : positive := 5;
    PIXEL_LATENCY  : positive := 4;
    COL_OFFSET     : natural  := 0;          -- GRAM offsets for the panel
    ROW_OFFSET     : natural  := 0;
    MADCTL         : std_logic_vector(7 downto 0) := x"C8"
  );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;
    -- rectangle request
    req       : in  std_logic;
    x0, x1    : in  natural range 0 to 127;
    y0, y1    : in  natural range 0 to 159;
    ready     : out std_logic;               -- init finished and idle
    done      : out std_logic;               -- pulse: rectangle written
    -- pixel source (graphics engine)
    pix_x     : out natural range 0 to 127;
    pix_y     : out natural range 0 to 159;
    pix_color : in  std_logic_vector(15 downto 0);
    -- LCD pins
    lcd_rst_n : out std_logic;
    spi_sck   : out std_logic;
    spi_mosi  : out std_logic;
    spi_cs_n  : out std_logic;
    spi_dc    : out std_logic
  );
end entity;

architecture rtl of lcd_driver is
  constant INIT : init_table_t := st7735s_init(MADCTL);

  type state_t is (S_RST_LOW, S_RST_WAIT, S_INIT, S_INIT_DELAY, S_READY,
                   S_HEADER, S_PIX_WAIT, S_PIX_HI, S_PIX_LO);
  signal state : state_t := S_RST_LOW;

  -- millisecond delay counter
  signal ms_div   : natural range 0 to CLK_PER_MS - 1 := 0;
  signal ms_left  : natural range 0 to 255 := 0;

  signal init_idx : natural range 0 to INIT'length - 1 := 0;

  -- window header: CASET xs xe, RASET ys ye, RAMWR
  type byte_array_t is array (0 to 10) of std_logic_vector(7 downto 0);
  signal header   : byte_array_t := (others => (others => '0'));
  signal hdr_idx  : natural range 0 to 10 := 0;

  -- rectangle being drawn
  signal rx0, rx1, cx : natural range 0 to 127 := 0;
  signal ry1, cy      : natural range 0 to 159 := 0;
  signal wait_cnt     : natural range 0 to PIXEL_LATENCY := 0;
  signal color        : std_logic_vector(15 downto 0) := (others => '0');

  -- SPI handshake
  signal spi_start, spi_is_data, spi_done : std_logic;
  signal spi_data : std_logic_vector(7 downto 0);
  signal sent     : std_logic := '0';    -- byte handed to SPI, awaiting done

  function byte(n : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(n, 8));
  end function;
begin
  ready <= '1' when state = S_READY else '0';
  pix_x <= cx;
  pix_y <= cy;

  u_spi : entity work.spi_master
    generic map (HALF_PERIOD => SPI_HALF)
    port map (clk => clk, rst => rst, start => spi_start, data => spi_data,
              is_data => spi_is_data, busy => open, done => spi_done,
              spi_sck => spi_sck, spi_mosi => spi_mosi,
              spi_cs_n => spi_cs_n, spi_dc => spi_dc);

  process (clk)
    variable ok : boolean;

    -- Hand one byte to the SPI master; finished = true once it has been sent.
    procedure send(b : std_logic_vector(7 downto 0); is_data : std_logic;
                   finished : out boolean) is
    begin
      finished := false;
      if sent = '0' then
        spi_data    <= b;
        spi_is_data <= is_data;
        spi_start   <= '1';
        sent        <= '1';
      elsif spi_done = '1' then
        sent <= '0';
        finished := true;
      end if;
    end procedure;

    -- Count down whole milliseconds; finished = true when ms_left is 0.
    procedure delay(finished : out boolean) is
    begin
      finished := ms_left = 0;
      if ms_left /= 0 then
        if ms_div = CLK_PER_MS - 1 then
          ms_div  <= 0;
          ms_left <= ms_left - 1;
        else
          ms_div <= ms_div + 1;
        end if;
      end if;
    end procedure;
  begin
    if rising_edge(clk) then
      spi_start <= '0';
      done      <= '0';
      if rst = '1' then
        state     <= S_RST_LOW;
        lcd_rst_n <= '0';
        ms_left   <= 1;
        ms_div    <= 0;
        init_idx  <= 0;
        sent      <= '0';
      else
        case state is
          when S_RST_LOW =>                       -- RESX low for 1 ms
            lcd_rst_n <= '0';
            delay(ok);
            if ok then
              lcd_rst_n <= '1';
              ms_left   <= 120;
              state     <= S_RST_WAIT;
            end if;

          when S_RST_WAIT =>                      -- 120 ms after reset
            delay(ok);
            if ok then
              init_idx <= 0;
              state    <= S_INIT;
            end if;

          when S_INIT =>
            case INIT(init_idx).kind is
              when K_CMD =>
                send(INIT(init_idx).value, '0', ok);
                if ok then
                  init_idx <= init_idx + 1;
                end if;
              when K_DATA =>
                send(INIT(init_idx).value, '1', ok);
                if ok then
                  init_idx <= init_idx + 1;
                end if;
              when K_DELAY_MS =>
                ms_left <= to_integer(unsigned(INIT(init_idx).value));
                ms_div  <= 0;
                state   <= S_INIT_DELAY;
              when K_END =>
                state <= S_READY;
            end case;

          when S_INIT_DELAY =>
            delay(ok);
            if ok then
              init_idx <= init_idx + 1;
              state    <= S_INIT;
            end if;

          when S_READY =>
            if req = '1' then
              header <= (CMD_CASET, x"00", byte(x0 + COL_OFFSET),
                         x"00", byte(x1 + COL_OFFSET),
                         CMD_RASET, x"00", byte(y0 + ROW_OFFSET),
                         x"00", byte(y1 + ROW_OFFSET),
                         CMD_RAMWR);
              hdr_idx <= 0;
              rx0 <= x0; rx1 <= x1; ry1 <= y1;
              cx  <= x0; cy  <= y0;
              state <= S_HEADER;
            end if;

          when S_HEADER =>
            -- bytes 0, 5, 10 are commands; the rest are parameters
            if hdr_idx = 0 or hdr_idx = 5 or hdr_idx = 10 then
              send(header(hdr_idx), '0', ok);
            else
              send(header(hdr_idx), '1', ok);
            end if;
            if ok then
              if hdr_idx = 10 then
                wait_cnt <= 0;
                state    <= S_PIX_WAIT;
              else
                hdr_idx <= hdr_idx + 1;
              end if;
            end if;

          when S_PIX_WAIT =>                      -- graphics pipeline delay
            if wait_cnt = PIXEL_LATENCY then
              color <= pix_color;
              state <= S_PIX_HI;
            else
              wait_cnt <= wait_cnt + 1;
            end if;

          when S_PIX_HI =>
            send(color(15 downto 8), '1', ok);
            if ok then
              state <= S_PIX_LO;
            end if;

          when S_PIX_LO =>
            send(color(7 downto 0), '1', ok);
            if ok then
              wait_cnt <= 0;
              state    <= S_PIX_WAIT;
              if cx /= rx1 then
                cx <= cx + 1;
              elsif cy /= ry1 then
                cx <= rx0;
                cy <= cy + 1;
              else
                done  <= '1';
                state <= S_READY;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
