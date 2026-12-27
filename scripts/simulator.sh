#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Build/Products/Debug-iphonesimulator/Riva.app"
device=$(xcrun simctl list devices available -j | python3 -c '
import sys, json
devices = json.load(sys.stdin)["devices"]
candidates = [v for k,vs in devices.items() if "iOS-26" in k for v in vs if "iPhone" in v["name"]]
print(next((v for v in candidates if v["name"] == "iPhone 17"),candidates[0])["udid"])
')
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
id=it.davidewastaken.riva
container=$(xcrun simctl get_app_container "$device" "$id" data)
report="$container/Documents/smoke.txt"
rm -f "$report"
xcrun simctl launch "$device" "$id" --riva-smoke
for i in {1..70}; do
  if [[ -f "$report" ]] && grep -qE '^(PASS|FAIL)' "$report"; then break; fi
  sleep 1
done
mkdir -p build/previews
xcrun simctl io "$device" screenshot build/previews/Home.png
cat "$report"
grep -q '^PASS' "$report"
