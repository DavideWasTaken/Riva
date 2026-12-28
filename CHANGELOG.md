# Changelog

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
