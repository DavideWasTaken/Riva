#!/bin/bash
# Optional admin helper for the repository description and topics.
set -euo pipefail
repo="DavideWasTaken/Riva"
test "$(gh api "repos/$repo" --jq .id)" = "1514382435"
gh repo edit "$repo" --description "A personal video library for iPhone, iPad and Mac built with SwiftUI and AVKit. Import M3U playlists, HLS streams and JSON catalogs, search across sources and resume playback on your device." \
  --add-topic swift --add-topic swiftui --add-topic ios --add-topic ipados \
  --add-topic macos --add-topic mac-catalyst --add-topic avkit --add-topic avplayer \
  --add-topic video-player --add-topic video-library --add-topic m3u --add-topic hls \
  --add-topic local-first --add-topic liquid-glass
gh api "repos/$repo" --jq '{description,topics,private}'
