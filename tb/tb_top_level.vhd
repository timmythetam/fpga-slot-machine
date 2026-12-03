-- tb_top_level.vhd
-- Whole design (top_level) driving a behavioural ST7735S model.
-- Scaled time: 1 ms = 1000 clocks, SPI SCK = clk/2, 20-clock debounce.
-- The model decodes the SPI stream (mode 0, DC, CASET/RASET/RAMWR) into a
-- 128x160 RGB565 frame buffer and writes PPM screenshots to sim/.
-- Checks:
--   * reset pulse, no SPI before reset recovery, exact init command order
--   * first full-screen write covers 128x160
--   * after boot, every write is a partial window (reel / panel / text row)
--   * reel display change times match the timetable (+/- 1 ms tick phase),
--     each reel stops on the stored final symbol and never changes after
--   * every reel change reaches the LCD (a write of that reel's window)
--   * no LCD traffic while nothing changes
--   * RIGGED spin wins, credits update, reel borders turn red
--   * spot colours on the frame buffer (banner, frame, reel window, sprite)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.slot_pkg.all;

entity tb_top_level is
end entity;

architecture sim of tb_top_level is
  constant T : time := 8 ns;
  constant CLK_PER_MS : positive := 1000;
  constant MS : time := CLK_PER_MS * T;

  signal clk : std_logic := '0';
  signal btn : std_logic_vector(1 downto 0) := "00";
  signal led : std_logic_vector(3 downto 0);
  signal sck, mosi, cs_n, dc, rst_n : std_logic;
  signal finished : boolean := false;

  -- frame buffer
  type fb_t is array (0 to 159, 0 to 127) of rgb565_t;
  type fb_pt is protected
    procedure set(y, x : natural; c : rgb565_t);
    impure function get(y, x : natural) return rgb565_t;
  end protected;
  type fb_pt is protected body
    variable mem : fb_t := (others => (others => x"0000"));
    procedure set(y, x : natural; c : rgb565_t) is
    begin
      mem(y, x) := c;
    end procedure;
    impure function get(y, x : natural) return rgb565_t is
    begin
      return mem(y, x);
    end function;
  end protected body;
  shared variable fb : fb_pt;

  -- model status
  signal windows_done : natural := 0;
  signal win_x0, win_x1, win_y0, win_y1 : natural := 0;   -- last completed
  signal window_started : natural := 0;
  signal cur_x0 : natural := 0;
  signal cmd_log_ok : boolean := false;
  signal bytes_seen : natural := 0;

  type reel_count_t is array (0 to 2) of natural;
  signal reel_writes : reel_count_t := (0, 0, 0);

  function hex16(v : rgb565_t) return string is
    constant H : string(1 to 16) := "0123456789ABCDEF";
    variable s : string(1 to 4);
  begin
    for i in 0 to 3 loop
      s(i + 1) := H(to_integer(unsigned(v(15 - 4 * i downto 12 - 4 * i))) + 1);
    end loop;
    return s;
  end function;
begin
  clk <= not clk after T / 2 when not finished;

  dut : entity work.top_level
    generic map (CLK_PER_MS => CLK_PER_MS, DEBOUNCE_CYCLES => 20, SPI_HALF => 1,
                 CHERRY_FILE => "test_rom/cherry_rgb565.mem",
                 HEART_FILE  => "test_rom/heart_rgb565.mem",
                 SEVEN_FILE  => "test_rom/seven_rgb565.mem")
    port map (sysclk => clk, btn => btn, led => led, lcd_sck => sck,
              lcd_mosi => mosi, lcd_cs_n => cs_n, lcd_dc => dc, lcd_rst_n => rst_n);

  ---------------------------------------------------------------------------
  -- ST7735S behavioural model
  ---------------------------------------------------------------------------
  lcd : process
    type cmds_t is array (natural range <>) of natural;
    constant INIT_CMDS : cmds_t := (16#01#, 16#11#, 16#3A#, 16#36#, 16#20#, 16#13#, 16#29#);
    variable sr : std_logic_vector(7 downto 0);
    variable b : natural;
    variable is_data : std_logic;
    variable cmd : natural := 0;
    variable param_n : natural := 0;
    variable xs, xe, ys, ye, px, py : natural := 0;
    variable hi : natural;
    variable have_hi : boolean := false;
    variable n_cmd : natural := 0;
    variable pixels, expect_pixels : natural := 0;
    variable reset_seen : boolean := false;
    variable reset_rise : time := 0 ns;
  begin
    -- reset: must be pulsed low, then >= 120 ms before any SPI traffic
    wait until rst_n = '0';
    wait until rst_n = '1';
    reset_rise := now;
    loop
      wait until falling_edge(cs_n);
      if not reset_seen then
        assert now - reset_rise >= 120 * MS
          report "FAIL: SPI traffic less than 120 ms after reset" severity failure;
        reset_seen := true;
      end if;
      for i in 7 downto 0 loop
        wait until rising_edge(sck);
        sr(i) := mosi;
      end loop;
      is_data := dc;
      b := to_integer(unsigned(sr));
      bytes_seen <= bytes_seen + 1;
      if is_data = '0' then
        cmd := b; param_n := 0; have_hi := false;
        if n_cmd < INIT_CMDS'length then
          assert b = INIT_CMDS(n_cmd)
            report "FAIL: init command " & integer'image(n_cmd) & " is "
              & integer'image(b) severity failure;
          if n_cmd = INIT_CMDS'length - 1 then
            cmd_log_ok <= true;
          end if;
        end if;
        n_cmd := n_cmd + 1;
        if cmd = 16#2C# then
          px := xs; py := ys; pixels := 0;
          expect_pixels := (xe - xs + 1) * (ye - ys + 1);
          cur_x0 <= xs;
          window_started <= window_started + 1;
        end if;
      else
        case cmd is
          when 16#3A# => assert b = 16#05# report "FAIL: COLMOD not RGB565" severity failure;
          when 16#2A# =>
            case param_n is
              when 1 => xs := b; when 3 => xe := b; when others => null;
            end case;
            param_n := param_n + 1;
          when 16#2B# =>
            case param_n is
              when 1 => ys := b; when 3 => ye := b; when others => null;
            end case;
            param_n := param_n + 1;
          when 16#2C# =>
            if not have_hi then
              hi := b; have_hi := true;
            else
              have_hi := false;
              assert px <= 127 and py <= 159 report "FAIL: pixel outside panel" severity failure;
              fb.set(py, px, std_logic_vector(to_unsigned(hi * 256 + b, 16)));
              pixels := pixels + 1;
              if px = xe then
                px := xs; py := py + 1;
              else
                px := px + 1;
              end if;
              if pixels = expect_pixels then
                win_x0 <= xs; win_x1 <= xe; win_y0 <= ys; win_y1 <= ye;
                windows_done <= windows_done + 1;
                for r in 0 to 2 loop
                  if xs = REEL_BOX_X(r) then
                    reel_writes(r) <= reel_writes(r) + 1;
                  end if;
                end loop;
              end if;
            end if;
          when others => null;
        end case;
      end if;
    end loop;
  end process;

  ---------------------------------------------------------------------------
  -- Every completed window after boot must be a known partial region
  ---------------------------------------------------------------------------
  windows : process (windows_done)
    variable ok : boolean;
  begin
    if windows_done = 1 then
      assert win_x0 = 0 and win_x1 = 127 and win_y0 = 0 and win_y1 = 159
        report "FAIL: first write is not the full screen" severity failure;
    elsif windows_done > 1 then
      ok := (win_y0 = REEL_BOX_Y and win_y1 = REEL_BOX_Y + REEL_BOX_W - 1)
            or (win_x0 = PANEL_X0 and win_y0 = PANEL_Y0 and win_y1 = PANEL_Y1)
            or (win_y0 = CRED_Y and win_y1 = CRED_Y + 7)
            or (win_y0 = MODE_Y and win_y1 = MODE_Y + 7);
      assert ok report "FAIL: unexpected window" severity failure;
      assert not (win_x1 - win_x0 = 127 and win_y1 - win_y0 = 159)
        report "FAIL: full-screen redraw after boot" severity failure;
    end if;
  end process;

  ---------------------------------------------------------------------------
  -- Stimulus and checks
  ---------------------------------------------------------------------------
  stim : process
    -- DUT internals (VHDL-2008 external names)
    alias dut_reels  is <<signal .tb_top_level.dut.reels  : symbol_array_t>>;
    alias dut_idle   is <<signal .tb_top_level.dut.idle   : std_logic>>;
    alias dut_rigged is <<signal .tb_top_level.dut.rigged : std_logic>>;
    alias dut_cred   is <<signal .tb_top_level.dut.credits : credits_t>>;
    alias dut_finals is <<signal .tb_top_level.dut.u_game.final_symbols : symbol_array_t>>;

    variable t0 : time;

    procedure dump(name : string) is
      file f : text;
      variable l : line;
      variable c : rgb565_t;
      variable r, g, bl : natural;
    begin
      file_open(f, name, write_mode);
      write(l, string'("P3 128 160 255")); writeline(f, l);
      for y in 0 to 159 loop
        for x in 0 to 127 loop
          c := fb.get(y, x);
          r := to_integer(unsigned(c(15 downto 11))) * 255 / 31;
          g := to_integer(unsigned(c(10 downto 5))) * 255 / 63;
          bl := to_integer(unsigned(c(4 downto 0))) * 255 / 31;
          write(l, integer'image(r) & " " & integer'image(g) & " " & integer'image(bl) & " ");
        end loop;
        writeline(f, l);
      end loop;
      file_close(f);
      report "screenshot " & name;
    end procedure;

    procedure expect_px(x, y : natural; c : rgb565_t; what : string) is
    begin
      assert fb.get(y, x) = c
        report "FAIL: " & what & " at (" & integer'image(x) & "," & integer'image(y)
          & ") is " & hex16(fb.get(y, x)) & " expected " & hex16(c) severity failure;
    end procedure;

    procedure press(i : natural) is
    begin
      btn(i) <= '1';
      wait for 100 * T;
      btn(i) <= '0';
      wait for 100 * T;
    end procedure;

    -- Spin and verify the reel timetable from the DUT's own reel outputs.
    procedure spin_and_check is
      variable last : symbol_array_t;
      variable t_ms : real;
      variable k : integer;
      variable expected_writes : reel_count_t;
      variable start_writes : reel_count_t;
      variable stored : symbol_array_t;
      variable changes : reel_count_t := (0, 0, 0);
    begin
      start_writes := reel_writes;
      btn(0) <= '1';
      wait until dut_idle = '0';
      t0 := now;
      wait for 100 * T;
      btn(0) <= '0';
      stored := dut_finals;
      last := dut_reels;
      while dut_idle = '0' loop
        wait until dut_reels'event or dut_idle'event;
        t_ms := real((now - t0) / T) / real(CLK_PER_MS);
        assert dut_finals = stored report "FAIL: final symbols changed mid-spin" severity failure;
        for i in 0 to 2 loop
          if dut_reels(i) /= last(i) then
            changes(i) := changes(i) + 1;
            -- nearest scheduled event for this reel
            k := integer((t_ms - real(REEL_START_MS(i))) / real(SYMBOL_CHANGE_MS));
            if t_ms > real(REEL_STOP_MS(i)) - 2.0 then
              assert abs(t_ms - real(REEL_STOP_MS(i))) <= 1.5
                report "FAIL: reel " & integer'image(i + 1) & " stop at "
                  & real'image(t_ms) & " ms" severity failure;
              assert dut_reels(i) = stored(i)
                report "FAIL: reel stopped on wrong symbol" severity failure;
            else
              assert k >= 0 and abs(t_ms - real(REEL_START_MS(i) + k * SYMBOL_CHANGE_MS)) <= 1.5
                report "FAIL: reel " & integer'image(i + 1) & " changed at "
                  & real'image(t_ms) & " ms (off timetable)" severity failure;
            end if;
          end if;
        end loop;
        last := dut_reels;
      end loop;
      t_ms := real((now - t0) / T) / real(CLK_PER_MS);
      report "spin finished after " & real'image(t_ms) & " ms; changes per reel: "
        & integer'image(changes(0)) & " " & integer'image(changes(1)) & " "
        & integer'image(changes(2));
      assert t_ms > 4999.0 and t_ms < 5003.0 report "FAIL: spin length" severity failure;
      for i in 0 to 2 loop
        assert dut_reels(i) = stored(i) report "FAIL: final reel symbol" severity failure;
        assert changes(i) >= 12 report "FAIL: too few symbol changes" severity failure;
      end loop;
      -- let the display catch up, then every reel change must have been drawn
      wait for 300 * MS;
      for i in 0 to 2 loop
        -- a win also redraws each reel once for the red border
        if led(2) = '1' then
          changes(i) := changes(i) + 1;
        end if;
        assert reel_writes(i) - start_writes(i) = changes(i)
          report "FAIL: reel " & integer'image(i + 1) & " LCD writes "
            & integer'image(reel_writes(i) - start_writes(i)) & " vs changes "
            & integer'image(changes(i)) severity failure;
      end loop;
      -- reels must not change after stopping
      last := dut_reels;
      wait for 500 * MS;
      assert dut_reels = last report "FAIL: reel changed after stop" severity failure;
    end procedure;

    variable before : natural;
    variable cred_before : natural;
  begin
    -- boot: init + full screen
    wait until windows_done = 1;
    assert cmd_log_ok report "FAIL: init sequence incomplete" severity failure;
    report "boot done at " & time'image(now) & ", init sequence correct";
    dump("screen_1_boot.ppm");
    expect_px(64, 2, C_BANNER, "banner");
    expect_px(0, 80, C_GOLD, "frame");
    expect_px(REEL_BOX_X(0), REEL_BOX_Y, C_GOLD, "reel border");
    expect_px(REEL_BOX_X(0) + 3, REEL_BOX_Y + 3, C_REEL_BG, "reel window");
    expect_px(REEL_BOX_X(0) + SPRITE_INSET + 8, REEL_BOX_Y + SPRITE_INSET, x"D8E3", "cherry test sprite");
    expect_px(REEL_BOX_X(0) + SPRITE_INSET, REEL_BOX_Y + SPRITE_INSET, C_REEL_BG, "transparent sprite pixel");

    -- idle: no traffic
    before := bytes_seen;
    wait for 200 * MS;
    assert bytes_seen = before report "FAIL: LCD traffic while idle" severity failure;

    -- RNG spin
    spin_and_check;
    assert to_integer(dut_cred) = 99 or to_integer(dut_cred) = 109
      report "FAIL: credits after first spin" severity failure;
    dump("screen_2_rng_result.ppm");

    -- mode change -> only the mode row is redrawn
    before := windows_done;
    press(1);
    wait for 100 * MS;
    assert dut_rigged = '1' report "FAIL: mode did not toggle" severity failure;
    assert windows_done = before + 1 and win_y0 = MODE_Y
      report "FAIL: mode change should redraw exactly the mode row" severity failure;

    -- RIGGED spin: take a screenshot mid-spin, then check the win
    cred_before := to_integer(dut_cred);
    btn(0) <= '1';
    wait until dut_idle = '0';
    wait for 100 * T;
    btn(0) <= '0';
    wait for 2600 * MS;
    dump("screen_3_spinning.ppm");
    wait until dut_idle = '1';
    -- let every region finish (scaled SPI is ~30x slower than real time)
    wait for 1000 * MS;
    assert led(2) = '1' report "FAIL: RIGGED spin did not win" severity failure;
    assert to_integer(dut_cred) = cred_before - 1 + WIN_PAYOUT
      report "FAIL: credits after RIGGED win" severity failure;
    before := bytes_seen;
    wait for 200 * MS;
    assert bytes_seen = before report "FAIL: display still busy after win" severity failure;
    expect_px(REEL_BOX_X(1), REEL_BOX_Y, C_RED, "win highlight border");
    dump("screen_4_rigged_win.ppm");

    report "PASS tb_top_level";
    finished <= true;
    wait;
  end process;
end architecture;
