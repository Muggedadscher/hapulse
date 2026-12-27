#!/bin/bash
# Trial: do two simulators per device (four in all) run the UI tests at the speed of one? Uses the products that a
# finished `mac-check.sh --parallel` built, builds nothing, posts nothing.
#
#   ui-lanes-trial.sh <repo root of the finished run> <output folder>
#
# The second simulators are clones ("iPhone 17 Pro B", "iPad Pro 13-inch (M5) B"), so they keep the answers a person
# gave (keyboard introductions, full-screen apps). They stay after the trial, shut down. Compare the times per test
# with the summary.txt of the full run on the same commit.
set -u
ROOT=${1:?repo root}; OUT=${2:?output folder}
RUN=$(ls "$ROOT"/apps/ios/build/DerivedData/Build/Products/*.xctestrun 2>/dev/null | head -1)
[ -n "$RUN" ] || { echo "no .xctestrun below $ROOT" >&2; exit 1; }
if pgrep -f "xcodebuild.*test" > /dev/null; then echo "a UI test is running" >&2; exit 1; fi
mkdir -p "$OUT"
# about six minutes each; both with Face ID, large type and the memory-hungry pages
A="testDoorPage testOverviewCards testPoolPage testSettingsPages testLargeText testMusicQueue"
B="testSecurityPage testDoorbell testEnergyPage testAssistant testRoomEdit testVideo testBatteryWindow"

newest() { # exact name: the udid on the newest iOS runtime
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
found = []
for rid, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", rid)
    found += [((int(m[1]), int(m[2])), d["udid"]) for d in devices if m and d["name"] == sys.argv[1]]
print(max(found)[1] if found else "")' "$1"
}

xcrun simctl shutdown all 2>/dev/null
SIMS=()
for name in "iPhone 17 Pro" "iPad Pro 13-inch (M5)"; do
  first=$(newest "$name"); [ -n "$first" ] || { echo "no simulator $name" >&2; exit 1; }
  second=$(newest "$name B")
  [ -n "$second" ] || second=$(xcrun simctl clone "$first" "$name B") || exit 1
  SIMS+=("$first" "$second")
done
for udid in "${SIMS[@]}"; do xcrun simctl boot "$udid" 2>/dev/null; done
for udid in "${SIMS[@]}"; do xcrun simctl bootstatus "$udid" -b > /dev/null || exit 1; done

load() { # one line: time, memory, swap, processor
  echo "$(date +%T) free $(memory_pressure 2>/dev/null | sed -nE 's/.*free percentage: ([0-9]+)%.*/\1/p') % | $(sysctl -n vm.swapusage) | $(top -l 2 -n 0 -s 2 | grep '^CPU usage' | tail -1)"
}
load | tee "$OUT/load.txt"

lane() { # folder name, udid, tests
  local out=$1 udid=$2 t only=(); shift 2
  for t in "$@"; do only+=("-only-testing:HAPulseUITests/ScreenshotTests/$t"); done
  TEST_RUNNER_SCREENSHOT_DIR="$OUT/$out" xcodebuild test-without-building -xctestrun "$RUN" \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$OUT/DerivedData-$out" \
    -resultBundlePath "$OUT/$out.xcresult" "${only[@]}" > "$OUT/$out.log" 2>&1
}
START=$SECONDS
lane iphone-a "${SIMS[0]}" $A & P1=$!
lane iphone-b "${SIMS[1]}" $B & P2=$!
lane ipad-a "${SIMS[2]}" $A & P3=$!
lane ipad-b "${SIMS[3]}" $B & P4=$!
while kill -0 $P1 2>/dev/null || kill -0 $P2 2>/dev/null || kill -0 $P3 2>/dev/null || kill -0 $P4 2>/dev/null; do
  load >> "$OUT/load.txt"; sleep 20
done
wait $P1; echo "iphone-a exit $?"; wait $P2; echo "iphone-b exit $?"; wait $P3; echo "ipad-a exit $?"; wait $P4; echo "ipad-b exit $?"
echo "all lanes: $((SECONDS - START)) s"
for udid in "${SIMS[@]}"; do xcrun simctl shutdown "$udid" 2>/dev/null; done
for out in iphone-a iphone-b ipad-a ipad-b; do
  echo "== $out"; grep -E "Test Case .*(passed|failed|skipped)" "$OUT/$out.log" | sed -E 's/.*ScreenshotTests (test[A-Za-z]+)\]. ([a-z]+) \(([0-9.]+) seconds\).*/  \1 \2 \3 s/'
done
cat "$OUT/load.txt"
