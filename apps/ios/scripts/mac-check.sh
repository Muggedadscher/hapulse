#!/bin/zsh
# [fork] The full check of the iOS app on Jannick's Mac (instead of the hosted macOS runner, since 08.12.2026):
# HAPulseKit tests, generated files up to date, Xcode project, then build, UI tests and screenshots on iPhone 17 Pro and
# iPad Pro 13-inch (M5), one simulator after the other (two at once overload the MacBook), on the newest iOS 27.
#
#   apps/ios/scripts/mac-check.sh           check the working tree
#   apps/ios/scripts/mac-check.sh --post    also report the result as commit status "Mac: iOS 27" on GitHub
#                                           (needs a clean tree and HEAD pushed; uses the gh login of the Mac)
#
# Screenshots, accessibility dumps, logs and result bundles: apps/ios/screenshots/mac/<commit>/ (not checked in).
# The Mac stays awake while the check runs (caffeinate); closing the lid still stops it.
set -u
POST=0
[ "${1:-}" = "--post" ] && POST=1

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

uitests() { # device type name, folder name
  local udid
  udid=$(simulator "$1") || { echo "no simulator for $1"; return 1; }
  echo "simulator $1 $udid"
  xcrun simctl shutdown all 2>/dev/null
  xcrun simctl boot "$udid" 2>/dev/null
  xcrun simctl bootstatus "$udid" -b || return 1
  rm -rf "$OUT/$2.xcresult"
  (cd apps/ios && TEST_RUNNER_SCREENSHOT_DIR="$OUT/$2" xcodebuild test -project HAPulse.xcodeproj -scheme HAPulse \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/DerivedData \
    -resultBundlePath "$OUT/$2.xcresult" CODE_SIGNING_ALLOWED=NO)
  local rc=$?
  grep -E "Test Case .*(passed|failed|skipped)" "$OUT/$2.log" 2>/dev/null | sed -E 's/.*ScreenshotTests (test[A-Za-z]+)\]. ([a-z]+).*/  \1 \2/' >> "$SUMMARY"
  xcrun simctl shutdown "$udid" 2>/dev/null
  return $rc
}

if [ ${#FAILED[@]} -eq 0 ]; then
  step iphone uitests "iPhone 17 Pro" iphone
  step ipad uitests "iPad Pro 13-inch (M5)" ipad
else
  note "skipped iphone, ipad (an earlier step failed)"
fi

if [ ${#FAILED[@]} -eq 0 ]; then
  note "all green; screenshots in $OUT"
  post success "Kit, generator, build and UI tests (iPhone, iPad) green"
  exit 0
fi
note "failed: ${FAILED[*]}"
post failure "failed: ${FAILED[*]}"
exit 1
