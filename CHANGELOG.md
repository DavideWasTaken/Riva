# Changelog

## 0.1.2 · Build 12

- Fix the navigation loop when opening a title in **Sources**. Back returns to the selected catalog.
- Choose a preferred player per channel. Switch between available servers during playback and resume compatible embedded videos.
- Show unfinished titles in **Continue watching**. When the current episode ends, a five-second countdown offers the next episode. Turn autoplay off in **Sources**.
- Recognize players that wait for a tap before creating the video, support deferred frames and limit extra waiting to slow players.
- Group confirmed duplicate cards, distinguish incomplete searches from empty results and show channel refresh status at a glance.

## 0.1.2 · Build 11

- Offer **Open player** when the selected embedded player loads without a direct video link. The player opens inside Riva only on request.
- Keep the title page hidden and block its scripts, pop-ups, additional frames and navigation. The external player can show its own ads.
- Distinguish a missing player request, an incomplete load and a loaded player with no compatible video URL.

## 0.1.2 · Build 10

- Prefer the main fullscreen player when a title also embeds a trailer. Keep the player in its original page even when metadata repeats the same link.
- Handle delayed video layout, lazy fullscreen frames and HTML documents with a UTF-8 byte order mark.
- Refresh the title on retry when an embedded player was the only option. Keep the selected episode or alternate link when one was chosen.

## 0.1.2 · Build 9

- Recognize a single labeled fullscreen player in a dedicated video container even when its URL has no player keywords.
- Keep this player in the original title page, limit the additional permission to the exact frame URL and report HTTP errors from that player separately.

## 0.1.2 · Build 8

- Open a channel in **Sources** to see its last refresh attempt, last successful import, cached title count and error details. A failed refresh keeps the previous catalog.
- Recognize more HTML5 video sources, lazy player attributes, structured video records and HLS links. Skip section links and filter more ads and previews.
- Distinguish problems loading a title, finding a playable URL and decoding a video. Explain when a page requires verification or a video depends on its web player.
- Check the device’s DNS results before catalog requests, including redirects, and before opening artwork or passing a media URL to the player.

## 0.1.1 · Build 7

- License Riva under the [MIT License](LICENSE) and include the notice in the app bundle.
- Tap **Play** to check for HTML5 video links added by JavaScript when the page has no compatible static link. Riva plays compatible videos in AVPlayer and saves progress as usual.
- Keep site scripts inactive during import and while browsing titles. The playback check runs in a temporary WebKit session with pop-ups blocked and web media paused.

## 0.1.1 · Build 5

- Read video links from more detail pages, including deferred media, episode buttons, structured JSON and plain URL lists.
- Try alternate player links when a page fails or points back to itself. Recognize HLS manifests without a file extension.
- Distinguish connection, certificate, HTTP and format errors. Retry the failed step with the selected episode and link.

## 0.1.1 · Build 4

- Show the search field as soon as the Search tab opens, without requiring a pull-down gesture.

## 0.1.1 · Build 3

- Simplified Home on iPhone. An empty library shows a short centered message, an add button at the top right and the bottom tabs.
- Removed the privacy panel from Sources. The [privacy guide](docs/architecture.md#privacy) explains what stays on the device and what sources receive.
- Replaced the featured banner and poster shelves with a grid of titles from imported sources.
- Removed sample media and the demo preference. Upgrades keep user sources, bookmarks and progress while filtering out sample entries.
- Moved the playback test clip out of the app bundle and into the simulator test fixtures.

## 0.1.0 · Preview

- Added local channel import, poster shelves, cross-source search and episode selection.
- Added AVKit playback, alternate links, bookmarks and local viewing progress.
- Added the Italian and English interface, Mac Catalyst target and Liquid Glass controls.
- Included six original sample clips, parser fixtures and Apple build checks.
