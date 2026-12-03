#!/usr/bin/env bash
# Run every testbench with GHDL (VHDL-2008). Results go to sim/results.txt,
# LCD screenshots from tb_top_level to sim/*.ppm (+ .png if python works).
# Usage: bash scripts/run_sim.sh [testbench ...]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/sim"

SRC="slot_pkg clock_enable button_debounce prng mode_controller reel_controller
     payout_calculator credit_manager slot_machine_controller slot_game
     spi_master lcd_init lcd_driver font_rom sprite_rom graphics_engine
     display_manager top_level"
TBS="${*:-tb_button_debounce tb_prng tb_mode_controller tb_reel_controller
     tb_payout_calculator tb_credit_manager tb_spi_master tb_slot_machine
     tb_top_level}"

# simulation-only sprite data (NOT the artwork)
python "$ROOT/tools/convert_sprites.py" --test-pattern test_rom > /dev/null

rm -f work-obj08.cf
for f in $SRC; do ghdl -a --std=08 "$ROOT/src/$f.vhd" || exit 1; done
for t in $TBS; do ghdl -a --std=08 "$ROOT/tb/$t.vhd" || exit 1; done

: > results.txt
fail=0
for t in $TBS; do
  ghdl -e --std=08 "$t" || { echo "ELAB FAIL $t" | tee -a results.txt; fail=1; continue; }
  start=$(date +%s)
  if ghdl -r --std=08 "$t" --assert-level=error > "$t.log" 2>&1 && grep -q "PASS $t" "$t.log"; then
    echo "PASS $t ($(( $(date +%s) - start )) s)" | tee -a results.txt
  else
    echo "FAIL $t  (see sim/$t.log)" | tee -a results.txt
    tail -5 "$t.log"
    fail=1
  fi
done

# convert screenshots for viewing
python - <<'EOF' 2>/dev/null
import glob, sys
sys.path.insert(0, "../tools")
from convert_sprites import write_png
for p in glob.glob("screen_*.ppm"):
    tok = open(p).read().split()
    w, h = int(tok[1]), int(tok[2]); v = list(map(int, tok[4:]))
    z = 3
    px = [(v[3*(y//z*w + x//z)], v[3*(y//z*w + x//z)+1], v[3*(y//z*w + x//z)+2], 255)
          for y in range(h*z) for x in range(w*z)]
    write_png(p[:-4] + ".png", w*z, h*z, px)
EOF
exit $fail
