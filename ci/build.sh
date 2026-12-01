#!/usr/bin/env bash
# Build the core on Linux inside a Quartus container, with the author's own
# build_hw.sh. The author's scripts carry Windows line endings and one Windows
# path; both are adapted here, in the runner's checkout only. No source file
# of the core is changed by this script.
#   ci/build.sh <macros> <outname> [seed]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MACROS="${1:?macros}"; OUTNAME="${2:?outname}"; SEED="${3:-}"
OUT="$ROOT/ci_results"; mkdir -p "$OUT"
cd "$ROOT"

QMAP="$(command -v quartus_map || find /opt -type f -name quartus_map 2>/dev/null | grep -v linux64 | head -1)"
[ -n "$QMAP" ] || { echo "FATAL: no quartus_map in the image" >&2; exit 3; }
export QBIN="$(dirname "$QMAP")"
export SV2V="$ROOT/ci_tools/sv2v-Linux/sv2v"
[ -x "$SV2V" ] || { echo "FATAL: no sv2v at $SV2V" >&2; exit 3; }
{
  echo "quartus: $("$QBIN/quartus_sh" --version | tr '\n' ' ')"
  echo "sv2v: $("$SV2V" --version) sha256 $(sha256sum "$SV2V" | cut -d' ' -f1)"
  echo "source: ${SOURCE_COMMIT:-unknown}"
  echo "macros: $MACROS"; echo "outname: $OUTNAME"
} | tee "$OUT/identity.txt"

sed -i 's/\r$//' quartus/*.sh Arcade-SmashTV.qsf
# The input-hash step lists the author's unpublished test files under its default profile;
# any other profile name hashes the core's own sources only.
[ -f quartus/hw_build_profile ] || echo ci > quartus/hw_build_profile
grep -q '^QBIN=/c/intelFPGA_lite/17.0/quartus/bin64$' quartus/build_hw.sh || { echo "FATAL: build_hw.sh is not as expected" >&2; exit 3; }
sed -i 's|^QBIN=/c/intelFPGA_lite/17.0/quartus/bin64$|QBIN="${QBIN:?}"|' quartus/build_hw.sh
# The MiSTer framework picks its PLL file list by Quartus major version and ships lists for
# 13 and 17 only. Under a newer Quartus, use the list for 17 (the same PLL files).
QMAJOR="$("$QBIN/quartus_sh" --version | grep -oE 'Version [0-9]+' | head -1 | grep -oE '[0-9]+')"
[ -f "sys/pll_q$QMAJOR.qip" ] || { cp sys/pll_q17.qip "sys/pll_q$QMAJOR.qip"; echo "pll list: pll_q17.qip used as pll_q$QMAJOR.qip" | tee -a "$OUT/identity.txt"; }
if [ -n "$SEED" ]; then
  grep -q '^set_global_assignment -name SEED ' Arcade-SmashTV.qsf || { echo "FATAL: no SEED line" >&2; exit 3; }
  sed -i -E "s/^(set_global_assignment -name SEED )[0-9]+/\1$SEED/" Arcade-SmashTV.qsf
fi
echo "seed: $(grep -a 'name SEED' Arcade-SmashTV.qsf | tr -d '\r')" | tee -a "$OUT/identity.txt"

set +e
bash quartus/build_hw.sh "$MACROS" "$OUTNAME" 2>&1 | tee "$OUT/build.log"
rc=${PIPESTATUS[0]}
set -e
echo "build_hw exit: $rc" | tee -a "$OUT/identity.txt"
cp -f build_syn/*.log "$OUT/" 2>/dev/null || true
find output_files -type f \( -name '*.summary' -o -name '*.rpt' \) -exec cp -f {} "$OUT/" \; 2>/dev/null || true
if [ -f "releases/$OUTNAME.rbf" ]; then
  cp -f "releases/$OUTNAME.rbf" "$OUT/"
  sha256sum "$OUT/$OUTNAME.rbf" | tee "$OUT/rbf.sha256"
fi
grep -a -h -iE "Worst-case .* slack|Timing requirements not met" build_syn/hw_sta.log 2>/dev/null | tee "$OUT/slack.txt" || true
exit "$rc"
