#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest='generic/platform=iOS Simulator'
if [[ "${1:-}" == "mac" ]]; then dest='platform=macOS,variant=Mac Catalyst'; fi
xcodebuild -project Riva.xcodeproj -scheme Riva -configuration Debug -derivedDataPath "$PWD/build" -destination "$dest" CODE_SIGNING_ALLOWED=NO build
