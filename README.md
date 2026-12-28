# Riva

**A personal video library for iPhone, iPad and Mac.** Paste your sources, browse movies and series together, and resume the episode you started. Your device handles the catalog, search and playback. No Riva account, hosted backend or ad SDK.

[![Build and parser checks](https://github.com/DavideWasTaken/Riva/actions/workflows/checks.yml/badge.svg)](https://github.com/DavideWasTaken/Riva/actions/workflows/checks.yml)
![Platform](https://img.shields.io/badge/iOS%20%2F%20macOS-26%2B-162230)
![Interface](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-83e4cb)
![Languages](https://img.shields.io/badge/UI-EN%20%C2%B7%20IT-ffbd97)

[Preview](#preview) · [Quick start](#quick-start) · [Add a source](#add-a-source) · [Formats](docs/sources.md) · [Architecture](docs/architecture.md) · [Validation](docs/testing.md) · [Privacy](docs/architecture.md#privacy) · [Contributing](CONTRIBUTING.md)

## Inside the app

Riva starts with an empty library. A short message appears in the center of Home until you import your first titles. Tap **+** in the top-right corner to add a source. The app comes with no videos or channels.

| Screen | What you can do |
| --- | --- |
| Home | Browse a grid of titles from your sources and resume watching. |
| Search | Search the cached library and supported web forms in one place. |
| Details | Change seasons, select an episode, choose available links and play with AVKit. |
| Saved | Keep a bookmark on this device. |
| Sources | Paste up to 30 addresses, refresh a channel and change the app language. |

## Preview

<details>
<summary>Open the iPhone Simulator capture</summary>

<p align="center"><img src="docs/Home.png" alt="Home with a short message in the center, an Add button at the top right and tabs along the bottom" width="340"></p>

</details>

## Quick start

Use a Mac with Xcode 26 or newer. The app has no package dependencies.

```sh
git clone https://github.com/DavideWasTaken/Riva.git
cd Riva
open Riva.xcodeproj
```

1. Choose the **Riva** scheme and an iOS 26 simulator or **My Mac (Mac Catalyst)**. Press **⌘R**.
2. On a physical iPhone, add your Apple Account in Xcode Settings, then select your team in **Riva → Signing & Capabilities**. Use a unique bundle identifier if prompted.
3. Pair your iPhone, enable Developer Mode if prompted, select it as the destination and press **⌘R**. Keep the same bundle identifier when updating.

A free [Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account) allows testing on your own device. Check the expiration date of your provisioning profile and reinstall from Xcode when needed. The Mac can be off during playback.

**Language** · The first iOS launch uses the Mac build language when it is Italian or English, with device language as a fallback. Mac Catalyst starts in System mode. Change at any time under **Sources → Language** or **Sorgenti → Lingua**. Other system languages fall back to English.

## Add a source

Press **+** on Home or **Sources → Add sources**. Paste an HTTPS website, catalog, playlist or direct media URL per line. Tap **Import** and open the resulting channel. Only add trusted sources you have permission to access.

Riva reads supported page structures locally. It never opens a provider page for browsing. A site with an unfamiliar structure, a JavaScript-only player, sign-in or protected playback may return no results. A poster does not guarantee a playable video. Riva includes no commercial channels or subscriptions and cannot remove ads embedded in the stream.

See [source examples and limits](docs/sources.md) before reporting an unsupported site.

## Development

- [Component map and privacy boundaries](docs/architecture.md)
- [Build commands, tests and device checklist](docs/testing.md)
- [Contributing and review guidance](CONTRIBUTING.md)
- [Security reporting](SECURITY.md)
- [Version history](CHANGELOG.md)

**Topics** · `swift` `swiftui` `ios` `mac-catalyst` `liquid-glass` `avkit` `media-player` `hls` `m3u` `video-library` `local-first`
