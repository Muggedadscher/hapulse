#!/bin/zsh
# [fork] The full check of the iOS app on Jannick's Mac (instead of the hosted macOS runner, since 08.12.2026):
# HAPulseKit tests, generated files up to date, Xcode project, then build, UI tests and screenshots on iPhone 17 Pro and
# iPad Pro 13-inch (M5) on the newest iOS 27, one simulator after the other unless --parallel.
#
#   apps/ios/scripts/mac-check.sh           check the working tree
#   apps/ios/scripts/mac-check.sh --post    also report the result as commit status "Mac: iOS 27" on GitHub
#                                           (needs a clean tree and HEAD pushed; uses the gh login of the Mac)
#   --only testA,testB   only these UI tests (names of ScreenshotTests, e.g. testEnergyPage), for an intermediate
#                        state such as after a test fix: minutes instead of 40. Never with --post, the status of a
#                        commit always comes from the full run.
#   --device iphone|ipad only this simulator (intermediate states, like --only; never with --post)
#   --parallel           build once, then iPhone and iPad at the same time (two simulators). Measured first
#                        (22.12.2026): in 2026 two at once once overloaded the MacBook; the summary notes the memory.
#   --erase-sims         below WARN_FREE_GB, erase the two test simulators (iPhone 17 Pro, iPad Pro 13-inch (M5))
#                        before the run, unless a UI test is running. Deletes everything in them; off by default so
#                        the script never deletes anything on its own (on Jannick's Mac allowed since 23.12.2026).
#
# Screenshots, accessibility dumps, logs and result bundles: apps/ios/screenshots/mac/<commit>/ (not checked in).
# The Mac stays awake while the check runs (caffeinate); closing the lid still stops it.
#
# Disk: the check needs room for DerivedData, result bundles, screenshots and the simulators, whose data grows with
# every boot (mostly the iOS wallpaper store, about 15 GB a day on 23.12.2026). It refuses to start below
# MIN_FREE_GB (20 GB for --parallel, 15 GB otherwise), warns below WARN_FREE_GB (30 GB), and stops the simulators
# when the free space falls below STOP_FREE_GB (3 GB) during the run. Each can be set in the environment.
set -u
POST=0
ONLY=""
DEVICE=""
PARALLEL=0
ERASE_SIMS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --post) POST=1 ;;
    --only) shift; ONLY=${1:-} ;;
    --device) shift; DEVICE=${1:-} ;;
    --parallel) PARALLEL=1 ;;
    --erase-sims) ERASE_SIMS=1 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
if [ $POST = 1 ] && { [ -n "$ONLY" ] || [ -n "$DEVICE" ]; }; then
  echo "--post needs the full run: no --only, no --device" >&2; exit 2
fi
case "$DEVICE" in ""|iphone|ipad) ;; *) echo "--device iphone or ipad" >&2; exit 2 ;; esac
if [ $PARALLEL = 1 ] && [ -n "$DEVICE" ]; then echo "--parallel needs both devices" >&2; exit 2; fi
# -only-testing for xcodebuild (empty: every test)
ONLY_ARGS=()
for t in ${(s:,:)ONLY}; do ONLY_ARGS+=("-only-testing:HAPulseUITests/ScreenshotTests/$t"); done

ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel) || exit 2
cd "$ROOT" || exit 2
SHA=$(git rev-parse HEAD)
SHORT=${SHA[1,7]}
OUT="$ROOT/apps/ios/screenshots/mac/$SHORT"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
CONTEXT="Mac: iOS 27"

note() { print -r -- "$*" | tee -a "$SUMMARY"; }

# the udid of the newest-iOS simulator with this name (created if missing); the run and --erase-sims use it
simulator() { # device type name
  xcrun simctl list -j | python3 -c '
import json, re, subprocess, sys
name = sys.argv[1]
data = json.load(sys.stdin)
def version(rid):
    m = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", rid)
    return (int(m.group(1)), int(m.group(2))) if m else None
found = [(version(rid), d["udid"]) for rid, ds in data["devices"].items() if version(rid)
         for d in ds if d["name"] == name and d.get("isAvailable", True)]
if found:
    print(max(found)[1]); sys.exit(0)
general = [r for r in data["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable", True)
           and re.fullmatch(r".*SimRuntime\.iOS-\d+-\d+", r["identifier"])]
if not general:
    sys.exit("no iOS runtime")
runtime = max(general, key=lambda r: version(r["identifier"]))["identifier"]
types = {t["name"]: t["identifier"] for t in data["devicetypes"]}
print(subprocess.check_output(["xcrun", "simctl", "create", name, types[name], runtime], text=True).strip())
' "$1"
}

# free GB on the data volume (the repo, ~/Library/Developer and the swap all live there)
freegb() { df -k /System/Volumes/Data | awk 'NR == 2 { print int($4 / 1048576) }'; }
simsize() { # the data of the two test simulators, in GB
  du -sk ~/Library/Developer/CoreSimulator/Devices 2>/dev/null | awk '{ print int($1 / 1048576) }'
}
WARN_FREE_GB=${WARN_FREE_GB:-30}
STOP_FREE_GB=${STOP_FREE_GB:-3}
if [ $PARALLEL = 1 ]; then MIN_FREE_GB=${MIN_FREE_GB:-20}; else MIN_FREE_GB=${MIN_FREE_GB:-15}; fi
FREE=$(freegb)
TEST_SIMS=("iPhone 17 Pro" "iPad Pro 13-inch (M5)")
# A fresh simulator asks things a person answered once: the keyboard's introductions to swipe typing and its gestures
# pop up at the first tap, and since iPadOS 26 an erased iPad runs apps as windows (app name in the status bar, a
# handle at the corner), which changes every iPad picture. These are the answers a person gave on Jannick's Mac
# (24.12.2026, read back from the simulators' preferences).
presetsim() { # udid name
  local udid=$1 name=$2 key
  xcrun simctl boot "$udid" 2>/dev/null
  xcrun simctl bootstatus "$udid" > /dev/null 2>&1
  for key in DidShowContinuousPathIntroduction KeyboardDidShowProductivityTutorial DidShowGestureKeyboardIntroduction; do
    xcrun simctl spawn "$udid" defaults write com.apple.Preferences "$key" -bool true
  done
  if [[ $name == iPad* ]]; then # Settings → Multitasking & Gestures → "Full Screen Apps"
    for key in SBMedusaMultitaskingEnabled SBChamoisWindowingEnabled SBFlexibleWindowingPreviouslyEnabledAutomaticStageCreation; do
      xcrun simctl spawn "$udid" defaults write com.apple.springboard "$key" -bool false
    done
  fi
  xcrun simctl shutdown "$udid" 2>/dev/null # SpringBoard reads its preferences again at the next boot
}
erasesims() { # shutdown and erase exactly the two simulators the run uses, then wait up to 3 min for the space
  local name udid before=$FREE
  for name in "${TEST_SIMS[@]}"; do
    udid=$(simulator "$name") || { note "warning disk: no simulator $name"; continue; }
    xcrun simctl shutdown "$udid" 2>/dev/null
    if xcrun simctl erase "$udid"; then presetsim "$udid" "$name"; else note "warning disk: could not erase $name ($udid)"; fi
  done
  # APFS hands the space back over several minutes (24.12.2026: 29 GB right after, 76 GB ten minutes later), so the
  # wait ends at the warning level, not at the bare minimum
  local waited=0
  while FREE=$(freegb); [ "$FREE" -lt "$WARN_FREE_GB" ] && [ $waited -lt 180 ]; do sleep 15; waited=$((waited + 15)); done
  note "erased  the test simulators (${(j:, :)TEST_SIMS}): $before GB free before, $FREE GB after ${waited} s (APFS may hand back more later)"
}
# After a green full run: erase the two test simulators once they hold RESET_SIMS_GB or more (31.12.2026: 46 GB, 38 of
# them iOS wallpaper data). Allowed by Jannick on 31.12.2026 for exactly these two, so each needs its known udid AND its
# name, and must be shut down; every other simulator stays. Logs, pictures and result bundles are outside of them.
# A failed run keeps its simulators, and a problem here is only a warning: the result of the run stands.
RESET_SIMS_GB=${RESET_SIMS_GB:-20}
SESSION_FLAG=~/Developer/mac-zeiten/absprache/zweite-sitzung # another session works in its own simulator
typeset -A RESET_UDIDS=("iPhone 17 Pro" 2F82E128-B3DB-47BA-8B51-BD1925DEF941
  "iPad Pro 13-inch (M5)" F564B27B-0ADD-47FF-A42A-D3591DAA333B)
resetsims() {
  local name udid dirs=() size before start=$SECONDS devices=~/Library/Developer/CoreSimulator/Devices
  for name in "${TEST_SIMS[@]}"; do
    udid=${RESET_UDIDS[$name]:-}
    [ -n "$udid" ] && [ "$(simulator "$name")" = "$udid" ] \
      || { note "warning reset: $name is not the known simulator, nothing erased"; return 0; }
    xcrun simctl list devices | grep -F "($udid)" | grep -qF "(Shutdown)" \
      || { note "warning reset: $name is not shut down, nothing erased"; return 0; }
    dirs+=("$devices/$udid")
  done
  if pgrep -x xcodebuild > /dev/null; then note "warning reset: xcodebuild is running, nothing erased"; return 0; fi
  if [ -e "$SESSION_FLAG" ]; then note "warning reset: another session is at work, nothing erased"; return 0; fi
  size=$(du -sk "${dirs[@]}" 2>/dev/null | awk '{ s += $1 } END { print int(s / 1048576) }')
  if [ "$size" -lt "$RESET_SIMS_GB" ]; then note "        reset: the test simulators hold $size GB, kept"; return 0; fi
  before=$(freegb)
  for name in "${TEST_SIMS[@]}"; do
    udid=${RESET_UDIDS[$name]}
    if xcrun simctl erase "$udid"; then presetsim "$udid" "$name"; else note "warning reset: could not erase $name"; fi
  done
  note "        reset: the test simulators held $size GB, now $(du -sk "${dirs[@]}" 2>/dev/null \
    | awk '{ s += $1 } END { printf "%.1f", s / 1048576 }') GB; free $before GB before, $(freegb) GB after ($((SECONDS - start)) s)"
}
# only our own two: other projects keep simulators on the same Mac ("LearnHarness Test")
stopsims() {
  local name udid
  for name in "${TEST_SIMS[@]}"; do
    udid=$(simulator "$name") && xcrun simctl shutdown "$udid" 2>/dev/null
  done
  return 0
}
if [ $ERASE_SIMS = 1 ] && [ "$FREE" -lt "$WARN_FREE_GB" ]; then
  if pgrep -f "xcodebuild.*test" > /dev/null; then
    note "warning disk: $FREE GB free, but a UI test is running, so the simulators stay"
  else
    erasesims
  fi
fi
if [ "$FREE" -lt "$MIN_FREE_GB" ]; then
  note "FAILED  disk: $FREE GB free, needs $MIN_FREE_GB GB (simulators hold $(simsize) GB; xcrun simctl erase frees them)"
  exit 3
fi
[ "$FREE" -lt "$WARN_FREE_GB" ] && note "warning disk: $FREE GB free, simulators hold $(simsize) GB"

caffeinate -i -w $$ &

if [ $POST = 1 ]; then
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "--post needs a clean working tree (the status belongs to the commit)" >&2; exit 2
  fi
  if [ -z "$(git branch -r --contains "$SHA" 2>/dev/null)" ]; then
    echo "--post needs HEAD pushed to GitHub first" >&2; exit 2
  fi
  REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner) || exit 2
fi

post() { # state, description
  [ $POST = 1 ] || return 0
  gh api "repos/$REPO/statuses/$SHA" -f state="$1" -f context="$CONTEXT" -f description="$2" >/dev/null \
    || echo "could not post the commit status" >&2
}

FAILED=()
step() { # name, command...
  local name=$1; shift
  local start=$SECONDS
  if "$@" > "$OUT/$name.log" 2>&1; then
    note "ok      $name ($((SECONDS - start)) s)"
  else
    note "FAILED  $name ($((SECONDS - start)) s), log: $OUT/$name.log"
    FAILED+=("$name")
  fi
}

note "commit $SHA, $(xcodebuild -version | head -1), $(date '+%Y-%m-%d %H:%M')"
post pending "running on the Mac"

step kit swift test --package-path apps/ios/Packages/HAPulseKit

# The generator reads the web code and its packages (e.g. @sentinel-nvr/web): after a change to package-lock.json the
# installed modules are stale and the generated files differ for no reason (PR 238, 22.12.2026). So `npm ci` and the
# core build run again whenever the lock file differs from the last run's.
deps() {
  local stamp="$(git rev-parse --git-dir)/hp-mac-check-lock" now
  now=$(shasum -a 256 package-lock.json | cut -d' ' -f1)
  if [ -d node_modules ] && [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$now" ]; then
    print -r -- "package-lock.json unchanged, modules kept"; return 0
  fi
  npm ci --no-audit --no-fund || return 1
  npm run build -w @hapulse/core || return 1
  print -r -- "$now" > "$stamp"
}
step deps deps

generated() {
  TZ=UTC npx vitest run --config apps/ios/tools/export/vitest.config.mts || return 1
  local changed
  # where the generator writes (tools/export: Data, Generated, Fixtures); other untracked folders do not count
  changed=$(git status --porcelain -- apps/ios/Packages/HAPulseKit/Sources/HAPulseKit/Data \
    apps/ios/Packages/HAPulseKit/Sources/HAPulseKit/Generated apps/ios/Packages/HAPulseKit/Tests/HAPulseKitTests/Fixtures)
  [ -z "$changed" ] && return 0
  print -r -- "generated files differ from the web code:"; print -r -- "$changed"; return 1
}
step generated generated

step xcodegen zsh -c 'cd apps/ios && xcodegen generate'

# a simulator of the type on the newest iOS runtime that has one (reused); created once on the newest general iOS
# runtime if there is none (Xcode adds device-specific runtimes such as "iOS-27-2-iPhone19-4" too)

summarize() { # folder name: the test cases of that device's log into the summary
  grep -E "Test Case .*(passed|failed|skipped)" "$OUT/$1.log" 2>/dev/null \
    | sed -E 's/.*ScreenshotTests (test[A-Za-z]+)\]. ([a-z]+) \(([0-9.]+) seconds\).*/  \1 \2 \3 s/' >> "$SUMMARY"
}
uitests() { # device type name, folder name (one after the other: build and test in one go)
  local udid
  udid=$(simulator "$1") || { echo "no simulator for $1"; return 1; }
  echo "simulator $1 $udid"
  stopsims
  xcrun simctl boot "$udid" 2>/dev/null
  xcrun simctl bootstatus "$udid" -b || return 1
  rm -rf "$OUT/$2.xcresult"
  (cd apps/ios && TEST_RUNNER_SCREENSHOT_DIR="$OUT/$2" xcodebuild test -project HAPulse.xcodeproj -scheme HAPulse \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/DerivedData \
    -resultBundlePath "$OUT/$2.xcresult" "${ONLY_ARGS[@]}" CODE_SIGNING_ALLOWED=NO)
  local rc=$?
  summarize "$2"
  xcrun simctl shutdown "$udid" 2>/dev/null
  return $rc
}

# --parallel: build for testing once, then both simulators at the same time, each with its own result bundle and
# its own derived data for the logs (the products come from the one build through its .xctestrun file)
buildfortesting() {
  (cd apps/ios && xcodebuild build-for-testing -project HAPulse.xcodeproj -scheme HAPulse \
    -destination "generic/platform=iOS Simulator" -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO)
}
uitestsbuilt() { # device type name, folder name, udid
  rm -rf "$OUT/$2.xcresult"
  local run
  run=$(ls apps/ios/build/DerivedData/Build/Products/*.xctestrun 2>/dev/null | head -1)
  [ -n "$run" ] || { echo "no .xctestrun after build-for-testing"; return 1; }
  TEST_RUNNER_SCREENSHOT_DIR="$OUT/$2" xcodebuild test-without-building -xctestrun "$run" \
    -destination "platform=iOS Simulator,id=$3" -derivedDataPath "apps/ios/build/DerivedData-$2" \
    -resultBundlePath "$OUT/$2.xcresult" "${ONLY_ARGS[@]}"
}
parallel() {
  local phone pad
  phone=$(simulator "iPhone 17 Pro") || { note "FAILED  no iPhone simulator"; FAILED+=(iphone); return; }
  pad=$(simulator "iPad Pro 13-inch (M5)") || { note "FAILED  no iPad simulator"; FAILED+=(ipad); return; }
  stopsims
  xcrun simctl boot "$phone" 2>/dev/null; xcrun simctl boot "$pad" 2>/dev/null
  xcrun simctl bootstatus "$phone" -b > /dev/null && xcrun simctl bootstatus "$pad" -b > /dev/null \
    || { note "FAILED  boot"; FAILED+=(boot); return; }
  local start=$SECONDS
  uitestsbuilt "iPhone 17 Pro" iphone "$phone" > "$OUT/iphone.log" 2>&1 & local p1=$!
  uitestsbuilt "iPad Pro 13-inch (M5)" ipad "$pad" > "$OUT/ipad.log" 2>&1 & local p2=$!
  # memory while both run: the lowest free share in percent, once a minute (memory_pressure ends with it)
  local low=100 lowdisk=$(freegb)
  while kill -0 $p1 2>/dev/null || kill -0 $p2 2>/dev/null; do
    local free disk
    free=$(memory_pressure 2>/dev/null | sed -nE 's/.*free percentage: ([0-9]+)%.*/\1/p')
    [ -n "$free" ] && [ "$free" -lt "$low" ] && low=$free
    disk=$(freegb)
    [ "$disk" -lt "$lowdisk" ] && lowdisk=$disk
    if [ "$disk" -lt "$STOP_FREE_GB" ]; then
      note "FAILED  disk: only $disk GB free, stopping both simulators"
      xcrun simctl shutdown "$phone" 2>/dev/null; xcrun simctl shutdown "$pad" 2>/dev/null
      FAILED+=(disk)
      break
    fi
    sleep 15
  done
  wait $p1; local r1=$?
  wait $p2; local r2=$?
  note "        both simulators: $((SECONDS - start)) s, lowest free memory $low %, lowest free disk $lowdisk GB"
  for d in iphone ipad; do
    local r=$r1; [ $d = ipad ] && r=$r2
    if [ $r = 0 ]; then note "ok      $d"; else note "FAILED  $d, log: $OUT/$d.log"; FAILED+=("$d"); fi
    summarize "$d"
  done
  xcrun simctl shutdown "$phone" 2>/dev/null; xcrun simctl shutdown "$pad" 2>/dev/null
}

if [ ${#FAILED[@]} -eq 0 ]; then
  [ -n "$ONLY" ] && note "only: $ONLY"
  if [ $PARALLEL = 1 ]; then
    step build buildfortesting
    [ ${#FAILED[@]} -eq 0 ] && parallel
  else
    [ "$DEVICE" != ipad ] && step iphone uitests "iPhone 17 Pro" iphone
    [ "$DEVICE" != iphone ] && step ipad uitests "iPad Pro 13-inch (M5)" ipad
  fi
else
  note "skipped iphone, ipad (an earlier step failed)"
fi

if [ ${#FAILED[@]} -eq 0 ]; then
  note "all green; screenshots in $OUT"
  post success "Kit, generator, build and UI tests (iPhone, iPad) green"
  [ -z "$ONLY$DEVICE" ] && resetsims # only after the full run
  exit 0
fi
note "failed: ${FAILED[*]}"
post failure "failed: ${FAILED[*]}"
exit 1
