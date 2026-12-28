# How Riva reads a source

[Overview](../README.md) · [Formats](sources.md) · [Validation](testing.md)

## Data flow

The library starts empty. Home shows a short centered message when there are no titles. Once a channel supplies titles, a grid replaces the message. **Continue watching** appears only for unfinished titles. The app bundle contains no sample videos or posters.

```mermaid
flowchart TD
    A["Paste URLs"] --> B["Ephemeral URLSession"]
    B --> C{"Media response?"}
    C -->|Yes| D["Playable entry"]
    C -->|No| E["Detached HTML or text parser"]
    E --> F["Typed channel index"]
    F --> G["SwiftUI library and search"]
    G --> H["Selected episode or movie"]
    H -->|Play| I{"Compatible static link?"}
    D -->|Play| J["AVPlayer"]
    I -->|Yes| J
    I -->|No, HTTPS page| L["Temporary WebKit session"]
    L -->|HTML5 video URL| J
    L -->|Recognized player without a direct URL| M["Optional Open player button"]
    M -->|Tap| N["Embedded player inside Riva"]
    L -->|Failed or denied| O["Playback error"]
    J --> K["Local playback marker"]
```

## Boundaries

| Component | Responsibility |
| --- | --- |
| [Reader.swift](../Riva/Reader.swift) | Fetches pages, follows bounded lists, parses responses, resolves a selected item. |
| [Catalog.js](../Riva/Catalog.js) | Reads markup inside a detached template in a private WebKit content world. Only the bundled parser runs. |
| [Models.swift](../Riva/Models.swift) | Defines channels, titles, episodes, bookmarks and playback markers. Filters out legacy sample entries when loading a library. |
| [Diagnostics.swift](../Riva/Diagnostics.swift) | Classifies failures, provides Italian and English messages and checks DNS results before connections. |
| [Library.swift](../Riva/Library.swift) | Saves local state, refreshes channels and searches compatible forms. |
| [RivaApp.swift](../Riva/RivaApp.swift) | Hosts tab navigation, the Home grid, artwork and the add button. |
| [Sources.swift](../Riva/Sources.swift) | Import sheet, source health, language, preferences and search. |
| [Details.swift](../Riva/Details.swift) | Season selection, playback, alternate hosts and progress. |
| [WebPlayer.swift](../Riva/WebPlayer.swift) | Checks HTML5 video elements for HTTPS media links in a temporary WebKit session after Play. |
| [EmbeddedSession.swift](../Riva/EmbeddedSession.swift) | Displays a selected player on request, within the original page and a separate temporary WebKit session. |

## Privacy

The app has no Riva backend, analytics SDK, account or advertising service. Adding a channel contacts its server. Artwork, embedded players, playlists and videos may contact third parties. Search terms of at least two characters go to recognized GET forms after a short pause. A source may log your IP and requests. Add trusted sources only.

The local application support file contains URLs, including any query strings, and catalog data. A channel can also store its latest refresh time and an error category with a numeric HTTP or network code. The diagnostic fields exclude raw error messages and server responses. Do not paste credentials or long-lived private tokens. Removing a channel does not erase bookmarks or viewing history. Delete bookmarks separately and clear history under Sources. System device backups may include application data.

The catalog reader treats publisher markup as data during import and on title pages. After **Play**, if static lookup finds no compatible link, Riva can briefly load an HTTPS page in a separate, offscreen WebKit session. The page can run JavaScript, set temporary cookies and load third-party resources. WebKit uses a nonpersistent data store, blocks pop-ups and keeps web media paused. Riva passes a compatible video URL to AVPlayer without copying the session’s cookies.

When a title has no direct stream or episode links, a single labeled fullscreen iframe inside a video container can identify its player. The frame URL stays in memory for that title. Riva checks it in the parent document after **Play**, without converting it into a standalone link or sharing the permission across hosts, titles or episodes. The original frame policy remains in effect, and a denied request stops the check.

**Open player** requires a tap. When a channel prefers the embedded player, Riva can open the selected frame on the initial playback request. Riva restricts the parent document with an additional content security policy, permits a single child navigation to the selected URL and keeps the view covered until it can display that frame alone. A deferred frame can use its exact validated URL. The player can run its own scripts, load third-party resources and show ads. Closing it discards this session.

An isolated script reads elapsed time, duration and completion from a compatible video in the selected frame. It can seek to the saved position after playback starts. The player can observe that seek. Riva stores the marker locally, together with channel preferences, local channel identifiers and stable page destinations used for duplicate detection.

Riva does not click page controls, sign in, bypass access checks or circumvent DRM. Ads embedded in a stream remain part of the video. Riva checks the system resolver before catalog requests and their redirects, starting artwork loads, opening a player page, loading identified external player frames and handing the selected URL to AVPlayer. A local or reserved address stops that request. These checks do not pin addresses or isolate network traffic. AVPlayer and image downloads handle their own redirects. WebKit subresources can still contact other hosts.
