#!/bin/bash
# Optional repository administration. This command never changes visibility.
set -euo pipefail
repo="DavideWasTaken/Riva"
test "$(gh api "repos/$repo" --jq .id)" = "1514382435"
test "$(gh api "repos/$repo" --jq .private)" = true
gh repo edit "$repo" --description "An ad-free, on-device video library for iPhone and Mac. Import your own sources, search across catalogs and keep playback progress locally." \
  --add-topic swift --add-topic swiftui --add-topic ios --add-topic mac-catalyst \
  --add-topic liquid-glass --add-topic avkit --add-topic media-player \
  --add-topic hls --add-topic m3u --add-topic video-library --add-topic local-first
gh api "repos/$repo" --jq '{description,topics,private}'
