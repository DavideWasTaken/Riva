<p align="center">
  <img src="docs/riva-banner.jpg" width="100%" alt="Riva — Your personal video library">
</p>

<p align="center">
  <a href="https://github.com/DavideWasTaken/Riva/actions/workflows/checks.yml"><img alt="Build and catalog tests" src="https://github.com/DavideWasTaken/Riva/actions/workflows/checks.yml/badge.svg?branch=main"></a>
  <img alt="iOS, iPadOS and macOS 26 or later" src="https://img.shields.io/badge/iOS%20%C2%B7%20iPadOS%20%C2%B7%20macOS-26%2B-162230">
  <img alt="SwiftUI and AVKit" src="https://img.shields.io/badge/SwiftUI-AVKit-83e4cb">
  <img alt="English and Italian" src="https://img.shields.io/badge/EN-IT-ffbd97">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-83e4cb"></a>
</p>

**Riva** brings your playlists, movies and series together on iPhone, iPad and Mac. Search across your sources, save a title for later or pick up an episode where you left off. Your library lives on your device. You don’t need a Riva account or a server to run the app.

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#add-your-first-source">Add a source</a> ·
  <a href="docs/sources.md">Supported formats</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/screenshots/library.png" width="32%" alt="Home with six imported titles, movie and series filters, and playback progress">
  <img src="docs/screenshots/episodes.png" width="32%" alt="Series details with a season selector and episode list">
  <img src="docs/screenshots/sources.png" width="32%" alt="Sources with two example channels and language preferences">
</p>

<p align="center"><sub>iPhone 14 Pro simulator with an example catalog. Riva starts empty and includes no videos or subscriptions.</sub></p>

<details>
<summary>See first launch, import and saved titles</summary>

<p align="center">
  <img src="docs/screenshots/empty.png" width="32%" alt="The empty library with a plus button in the top right">
  <img src="docs/screenshots/import.png" width="32%" alt="Adding a catalog by pasting its HTTPS address">
  <img src="docs/screenshots/saved.png" width="32%" alt="Bookmarked titles in the Saved tab">
</p>

</details>

## Quick start

You’ll need a Mac with **Xcode 26 or later**. Riva uses Apple frameworks and has no third-party package dependencies.

```sh
git clone https://github.com/DavideWasTaken/Riva.git
cd Riva
open Riva.xcodeproj
```

Choose the **Riva** scheme, select an iOS 26 or later simulator or **My Mac (Mac Catalyst)**, then press **⌘R**.

<details>
<summary>Run on your iPhone or iPad</summary>

1. Sign in under **Xcode → Settings → Apple Accounts**.
2. Select the **Riva** target, open **Signing & Capabilities** and choose your team. If Xcode asks for a unique bundle identifier, choose one and keep it for future updates.
3. Connect and unlock your device. Trust the Mac and enable Developer Mode if prompted.
4. Select your device as the run destination and press **⌘R**. After installation, you can disconnect the Mac.

A free [Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account) supports testing on your own devices. When the provisioning profile expires, build and install again from Xcode.

</details>

## Add your first source

1. Tap **+** on Home. Paste up to 30 HTTPS addresses, one per line.
2. Tap **Import** and check the channel in **Sources**. Pull down to refresh it.
3. Return to **Home**, pick a movie or episode and tap **Play**. Riva remembers your position for native playback on this device.

| If you have | Add |
| --- | --- |
| A video or live stream | A direct MP4, MOV, M4V or HLS link that AVPlayer can play |
| A playlist | An extended M3U playlist or a text list of HTTPS addresses |
| A movie or series catalog | A JSON index or supported HTML page with links, posters or episode data |

Riva can also play some videos that a site adds with JavaScript. By default, Riva tries the native player first. If a recognized embedded player is available, **Open player** lets you interact with it inside Riva. You may need to tap Play again. External players can show ads.

Open a channel in **Sources** to choose **Automatic**, **Native only** or **Embedded**. Use the stack icon to switch servers when a title or episode offers multiple links. **Continue watching** shows unfinished titles with saved progress. Compatible embedded videos can also save progress. **Autoplay next episode** is enabled by default and can be turned off in **Sources**.

Use sources you have permission to access. The [source guide](docs/sources.md) includes sample JSON, episode formats and import limits.

## Privacy

Riva stores your catalog, bookmarks and viewing progress locally. It has no analytics or advertising SDK. Importing and playing a title contacts the servers that host its catalog, artwork and video. Search terms of two or more characters can also go to supported search forms on your sources.

Importing a catalog and opening a title leave website scripts inactive. After you tap **Play**, Riva may briefly run the page in a temporary WebKit session to find a video link. The page can contact third parties. Use trusted sources and avoid URLs that contain credentials or long-lived tokens. [Read about requests, storage and backups](docs/architecture.md#privacy).

## Development

Riva uses SwiftUI for navigation, WebKit for catalog parsing and video discovery, and AVKit for playback. The Mac app runs through Mac Catalyst. Choose English, Italian or the system language under **Sources → Language**.

[Architecture](docs/architecture.md) · [Build and test](docs/testing.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) · [MIT License](LICENSE)
