#!/usr/bin/env bash
# Runs on a macOS runner after the simulator build. Speaks a known phrase with the
# system voice, runs the app's own GigaAM code on it in the simulator and prints the result.
set -euo pipefail
app="${1:?path to Soz.app}"
work="$(mktemp -d)"

device="$(xcrun simctl list devices available | grep -E 'iPhone [0-9]+ Pro ' | tail -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"

say -v '?' | grep -E 'ru_RU|kk_KZ' || true
phrase="Завтра в десять утра встреча с Тимуром. Нужно подготовить смету и отправить договор до пятницы."
say -v Milena -o "$work/ru.aiff" "$phrase"
afconvert -f m4af -d aac@16000 -c 1 "$work/ru.aiff" "$work/ru.m4a"
echo "EXPECTED $phrase"

xcrun simctl launch --console-pty "$device" com.olzhasbyte.soz -demo selftest -audio "$work/ru.m4a" -lang ru 2>&1 | tee "$work/log" | grep -vE '^\s*$' | tail -60
grep -q "SELFTEST OK" "$work/log"
