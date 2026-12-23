#!/usr/bin/env bash
# Runs on a macOS runner: one newcomer walks through the app in the simulator and photographs each step.
# Usage: first-users.sh <testImpatient|testSkeptic|testSmallPhoneSlowNetwork|testBreaker|testLargeText|testLong|testSmallMemory|testLockScreen> <output folder>
set -euo pipefail
test="$1"
mkdir -p "$2"
out="$(cd "$2" && pwd)"
derived="${RUNNER_TEMP:-/tmp}/DerivedData"

bash scripts/prepare.sh simulator
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate --quiet

runtime="$(xcrun simctl list runtimes available -j | plutil -extract runtimes json -o - - | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-26[0-9-]*' | sort -V | tail -1)"
# The third-generation SE is the narrowest iPhone on this iOS: 375 points.
type="iPhone 17"
[[ "$test" = testSmallPhoneSlowNetwork || "$test" = testSmallMemory ]] && type="iPhone SE (3rd generation)"
device="$(xcrun simctl create newcomer "$type" "$runtime")"
echo "$type $runtime $device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >/dev/null
# System questions follow the language of the phone, not of the app.
xcrun simctl spawn "$device" defaults write "Apple Global Domain" AppleLanguages -array ru
xcrun simctl spawn "$device" defaults write "Apple Global Domain" AppleLocale -string ru_RU
xcrun simctl shutdown "$device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >/dev/null

words="Завтра в десять утра встреча с Тимуром. Нужно подготовить смету и отправить договор до пятницы."
if [ "$test" = testLong ]; then
  # About seven minutes: numbered sentences show if anything is lost or said twice where the pieces meet.
  words=""
  for i in $(seq 1 100); do words="$words Пункт номер $i. Обсудили смету и сроки."; done
  words="$words Последнее слово дыня."
fi
say -v Milena -o "$out/voice.aiff" "$words"
afinfo "$out/voice.aiff" | grep duration
afconvert -f adts -d aac@16000 -c 1 "$out/voice.aiff" "$out/voice.aac"
rm "$out/voice.aiff"

xcodebuild build-for-testing -project Soz.xcodeproj -scheme SozUITests -destination "id=$device" \
  -derivedDataPath "$derived" CODE_SIGN_IDENTITY=- -quiet
codesign -d --entitlements - "$derived/Build/Products/Debug-iphonesimulator/Soz.app" 2>&1 | head -20 || true

# The test asks for a network state by writing a word into this file.
control="$out/control"
echo on > "$control"
(
  last=on
  while sleep 1; do
    now="$(cat "$control" 2>/dev/null || true)"
    [ "$now" = "$last" ] && continue
    last="$now"
    echo "CONTROL $now"
    case "$now" in
      3g|off)
        (cat /etc/pf.conf; echo 'dummynet-anchor "soz"'; echo 'anchor "soz"') | sudo pfctl -q -f - || true
        if [ "$now" = 3g ]; then
          sudo dnctl pipe 1 config bw 750Kbit/s delay 100
          echo 'dummynet in quick proto { tcp udp } from any port 443 to any pipe 1' | sudo pfctl -q -a soz -f - || true
        else
          echo 'block drop quick proto { tcp udp } from any to any port 443' | sudo pfctl -q -a soz -f - || true
        fi
        sudo pfctl -q -e || true ;;
      on) sudo pfctl -q -f /etc/pf.conf || true; sudo dnctl -q flush || true ;;
    esac
  done
) &
helper=$!
trap 'kill $helper 2>/dev/null || true; sudo pfctl -q -f /etc/pf.conf || true; sudo dnctl -q flush || true' EXIT

status=0
TEST_RUNNER_SHOTS="$out" TEST_RUNNER_CONTROL="$control" TEST_RUNNER_VOICE="$out/voice.aac" \
  xcodebuild test-without-building -project Soz.xcodeproj -scheme SozUITests -destination "id=$device" \
  -derivedDataPath "$derived" -test-timeouts-enabled YES -default-test-execution-time-allowance 1500 -only-testing:"SozUITests/FirstUserTests/$test" 2>&1 | grep -E "error:|failed|passed|CONTROL|crash" || status=$?
rm -f "$out/voice.aac" "$control"
# What the app itself wrote, and the system about its downloads.
xcrun simctl spawn "$device" log show --last 40m --info --style compact \
  --predicate 'subsystem == "com.olzhasbyte.soz" OR eventMessage CONTAINS "RecordingAudioIntent" OR eventMessage CONTAINS "StopRecordingIntent" OR (process == "nsurlsessiond" AND (messageType == error OR messageType == fault))' 2>/dev/null | tail -300 > "$out/app.log" || true
grep -v nsurlsessiond "$out/app.log" | tail -40 || true
grep nsurlsessiond "$out/app.log" | tail -15 || true
# Smaller pictures: they are for reading, not for the store.
for file in "$out"/*.png; do sips -Z 1100 "$file" >/dev/null; done
cat "$out/log.txt"
ls "$out" | wc -l
# A failed walk must look failed.
exit "$status"
