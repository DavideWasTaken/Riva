# How Riva reads a source

[Overview](../README.md) · [Formats](sources.md) · [Validation](testing.md)

## Data flow

The library starts empty. Home shows a short centered message when there are no titles. Once a channel supplies titles, a grid replaces the message and lists unfinished titles first. The app bundle contains no sample videos or posters.

```mermaid
flowchart TD
    A["Paste URLs"] --> B["Ephemeral URLSession"]
    B --> C{"Media response?"}
    C -->|Yes| D["Playable entry"]
    C -->|No| E["Detached HTML or text parser"]
    E --> F["Typed channel index"]
    F --> G["SwiftUI library and search"]
    G --> H["Selected episode or movie"]
    H --> I["Resolve a compatible link"]
    D --> J["AVPlayer"]
    I --> J
    J --> K["Local playback marker"]
```

## Boundaries

| Component | Responsibility |
| --- | --- |
| [Reader.swift](../Riva/Reader.swift) | Fetches pages, follows bounded lists, parses responses, resolves a selected item. |
| [Catalog.js](../Riva/Catalog.js) | Reads markup inside a detached template in a private WebKit content world. Only the bundled parser runs. |
| [Models.swift](../Riva/Models.swift) | Defines channels, titles, episodes, bookmarks and playback markers. Filters out legacy sample entries when loading a library. |
| [Library.swift](../Riva/Library.swift) | Saves local state, refreshes channels and searches compatible forms. |
| [RivaApp.swift](../Riva/RivaApp.swift) | Hosts tab navigation, the Home grid, artwork and the add button. |
| [Sources.swift](../Riva/Sources.swift) | Import sheet, source health, language, preferences and search. |
| [Details.swift](../Riva/Details.swift) | Season selection, playback, alternate hosts and progress. |

## Privacy

The app has no Riva backend, analytics SDK, account or advertising service. Adding a channel contacts its server. Artwork, embedded players, playlists and videos may contact third parties. Search terms of at least two characters go to recognized GET forms after a short pause. A source may log your IP and requests. Add trusted sources only.

The local application support file contains URLs, including any query strings, and catalog data. Do not paste credentials or long-lived private tokens. Removing a channel does not erase bookmarks or viewing history. Delete bookmarks separately and clear history under Sources. System device backups may include application data.

The reader does not display provider pages or execute publisher scripts. It cannot remove ads already encoded in video. It does not automate logins, challenges or DRM. The catalog URL checks are not a network sandbox. AVPlayer and image downloads handle their own redirects.
