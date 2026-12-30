#!/bin/zsh
# [fork] Trial: the UI tests inside the app (scheme HAPulseInApp) on this Mac, next to the same tests through XCUITest.
# Never a commit status, no pictures to GitHub; own DerivedData in build/dd-inapp, results in build/inapp-trial/.
#
#   scripts/inapp-trial.sh build [all]      compile only (all errors in one list; "all" also for xcui)
#   scripts/inapp-trial.sh probe            read, touch and photograph the app once
#   scripts/inapp-trial.sh inapp [a,b|all]  the tests inside the app
#   scripts/inapp-trial.sh xcui  [a,b|all]  the same tests from outside, to compare
#   HP_QUICK=test|all ... xcui              from outside, scenes follow without a new process (UITests/QuickStart.swift)
#   HP_SPEED=10 ... inapp                   animations ten times as fast, only to measure what they cost
#   OPT=1 ... build, then OPT=1 ... inapp   compiled with optimisation, in build/dd-inapp-o
#   SIM="iPad Pro 13-inch (M5)" ...         another simulator (default iPhone 17 Pro)
#
# Refuses to start while another xcodebuild runs. Touches only the simulator it uses and shuts it down only if it
# booted it itself.
set -u
cd "$(dirname "$0")/.." || exit 2
WHAT=${1:-build}
WHICH=${2:-testScenes,testPoolManual,testPoolUnreachable,testSecurityPage,testAvatarMenu,testScenesPage,testOverviewEdit,testSystemPage}
SIM=${SIM:-iPhone 17 Pro}
MIN=${MIN:-19} # GB that stay free for the other runs on this Mac
if pgrep -x xcodebuild >/dev/null; then echo "another xcodebuild is running, not started" >&2; exit 3; fi
FREE=$(df -g . | awk 'NR==2 {print $4}')
if [ "$FREE" -lt $((MIN + 1)) ]; then echo "only $FREE GB free, not started" >&2; exit 3; fi
UDID=$(xcrun simctl list devices available | grep -F "    $SIM (" | tail -n 1 | grep -oE '[0-9A-F-]{36}')
[ -n "$UDID" ] || { echo "no simulator $SIM" >&2; exit 2; }
OUT="$PWD/build/inapp-trial/${SIM%% *}"
mkdir -p "$OUT"
BASE=(-project HAPulse.xcodeproj -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/dd-inapp CODE_SIGNING_ALLOWED=NO)
# optimised, to measure: the app itself computes on the main thread the tests wait for
[ -n "${OPT:-}" ] && BASE=(${BASE/dd-inapp/dd-inapp-o} SWIFT_OPTIMIZATION_LEVEL=-O ENABLE_TESTABILITY=YES)

MINE=0
if [ "$WHAT" != build ] && ! xcrun simctl list devices booted | grep -q "$UDID"; then
  MINE=1
  xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b >/dev/null
fi
trap '[ $MINE = 1 ] && xcrun simctl shutdown "$UDID"' EXIT

# test names of a target
picked() {
  [ "$WHICH" = all ] && return
  for t in ${(s:,:)WHICH}; do echo "-only-testing:$1/ScreenshotTests/$t"; done
}

run() { # scheme, target, folder
  local t0=$(date +%s)
  rm -rf "$OUT/$3.xcresult"
  local args=()
  [ "$1" = HAPulseProbe ] || args=($(picked "$2"))
  TEST_RUNNER_HP_QUICK="${HP_QUICK:-}" TEST_RUNNER_HP_SPEED="${HP_SPEED:-1}" TEST_RUNNER_SCREENSHOT_DIR="$OUT/$3" caffeinate -i xcodebuild test-without-building "${BASE[@]}" -scheme "$1" \
    "${args[@]}" -resultBundlePath "$OUT/$3.xcresult" > "$OUT/$3.log" 2>&1 &
  local job=$!
  # stops only this run when the disk gets tight
  while kill -0 $job 2>/dev/null; do
    if [ "$(df -g . | awk 'NR==2 {print $4}')" -lt "$MIN" ]; then
      echo "less than $MIN GB free, run stopped"; pkill -P $job xcodebuild || kill $job; break
    fi
    sleep 5
  done
  wait $job
  local rc=$?
  grep -E "^Test Case .*(passed|failed)|error:|encountered an error|^COST" "$OUT/$3.log" | cut -c1-600
  [ -n "${HP_QUICK:-}" ] && echo "starts without a new process: $(grep -c '^QUICKSTART$' "$OUT/$3.log"), no answer: $(grep -c 'QUICKSTART no answer' "$OUT/$3.log")"
  echo "$3: exit $rc, $(( $(date +%s) - t0 )) s"
  return $rc
}

case "$WHAT" in
  build)
    xcodegen generate >/dev/null || exit 1
    rc=0
    schemes=(HAPulseInApp HAPulseProbe)
    [ "${2:-}" = all ] && schemes+=(HAPulse)
    for s in $schemes; do
      t0=$(date +%s)
      caffeinate -i xcodebuild build-for-testing "${BASE[@]}" -scheme $s > "$OUT/build-$s.log" 2>&1 || rc=1
      echo "== $s $(( $(date +%s) - t0 )) s"
      grep -E "error:|TEST BUILD" "$OUT/build-$s.log" | sort -u | cut -c1-300 | head -60
    done
    exit $rc ;;
  probe) run HAPulseProbe HAPulseProbeTests probe ;;
  inapp) run HAPulseInApp HAPulseInAppTests inapp ;;
  xcui) run HAPulse HAPulseUITests xcui ;;
  *) echo "build, probe, inapp or xcui" >&2; exit 2 ;;
esac
