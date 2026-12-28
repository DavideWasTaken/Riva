# Source reference

[Overview](../README.md) · [Architecture](architecture.md) · [Tests](testing.md)

Use **Sources → Add sources**. Paste one HTTPS address per line. A bare domain is interpreted as HTTPS. Duplicate addresses in one batch are merged. Pull down to refresh an index. Swipe left to retry or remove one.

| Input | Expected content |
| --- | --- |
| Website | Static HTML with catalog cards, linked posters, movie or series anchors, JSON-LD or supported embedded page state. |
| Search | A same-origin GET form with a named search field. Local filtering works without a form. |
| Channel list | UTF-8 lines with absolute HTTPS URLs, or a JSON array of URLs. |
| Catalog | JSON with items or links to separate movies, series and other indexes. |
| Title details | HTML video and source elements with `src` or `data-src`, supported player embeds, lists of HTTPS links, or JSON with `links` or `sources`. |
| Episodes | Numbered text lines, episode buttons with `data-season`, `data-episode` and `data-url`, JSON `episodes` arrays, or structured TVEpisode records. |
| Video | Direct MP4, MOV, M4V or HLS compatible with AVPlayer. |
| M3U | Extended M3U station entries. A playlist with HLS tags is handled as one stream. |

## Example data

The following domains are placeholders. Replace them with addresses for content you are authorized to use.

```json
{
  "items": [
    {"title": "North", "img": "https://media.example.org/north.jpg", "links": "https://media.example.org/north.mp4"},
    {"title": "Tides", "url": "https://media.example.org/tides.txt", "isSerieTv": true}
  ]
}
```

The second record points to a simple text document.

```text
1x01 - https://media.example.org/1.mp4
1x02 - https://media.example.org/2.m3u8
```

## Limits in 0.1

Each import accepts 30 addresses. Each channel reads up to 12 pages and keeps up to 600 entries. The parser limits pages to 400 cards and the network layer caps non-video responses at 3 MB. A remote list expands one level. A JSON index can give a next-page URL. Search is limited to 18 recognized endpoints. The app preserves the previous catalog on refresh failure.

## How Play works

Riva checks static links first. For an HTTPS page without a compatible link, tapping **Play** lets Riva briefly run the page’s scripts in the background. If a standard HTML5 video element exposes a playable HTTPS URL, AVPlayer opens it and tracks your progress.

When a page contains a clearly labeled fullscreen player and a separate trailer, Riva checks the main player in the original page. **Retry** refreshes a title that had only an embedded player, since its address can change. If the refreshed page offers episodes, choose one to continue.

If that player loads without a compatible video link or loads on demand, **Open player** displays the player inside Riva. Tap its own play control if needed. The player can load third-party content and show ads. Exit with the close button. A standard HTML5 video with an observable duration and seekable position can resume on the next visit. Riva does not offer this option after a denied request, sign-in challenge or detected protected media.

Set **Preferred player** in a channel. **Automatic** tries native playback first. **Native only** hides the interactive player option. **Embedded** opens the selected frame when available after you request playback. Direct links still use AVPlayer. Use the stack icon to choose a different link for the same title or episode.

For series with indexed episodes, Riva offers the next episode after the current one ends. The default five-second countdown can be cancelled. Turn off **Autoplay next episode** under **Sources** to advance manually. Some players still need a tap to start each video.

## Checking a channel

Open **Sources**, choose a channel and expand **Diagnostics**. **Refresh and check** repeats the catalog import on the device. It can contact catalog servers and linked pages without starting playback. A previous version may have recorded only that a refresh failed. Refresh once to capture the reason. A successful catalog import does not verify any individual video.

If DNS returns a local or reserved address, Riva stops that request. This result alone cannot identify the cause. Check that the source address is current and belongs to a provider you trust.

The channel dot reflects catalog refresh status. Green indicates success, orange a partial result, red a failure and gray an untested channel. A failed search can still return cached and partial results.

Opening titles lets Riva compare their final page addresses. **Refresh and check** also compares up to two pairs of similar HTML cards using HTTPS HEAD requests. Riva groups confirmed matches in the library view and retains the card with artwork when possible. The original source records stay intact.

## When playback fails

The catalog and video may come from different servers. A title can have artwork even when its video is unavailable. Static lookup checks up to four alternatives per page, with at most eight page requests across three levels. Use **Sources** on the title or episode to choose another link when available.

Riva requires a trusted HTTPS certificate. Pages that only expose `blob:` URLs, require session cookies or wait for a click or sign-in may fail. Riva does not bypass access controls or DRM.

Catalog imports still read static markup. To support a new static format, add a minimal offline fixture to [the tests](../Tests/catalog.py) and handle that structure in the bundled parser. Avoid embedding provider URLs, personal cookies or private response bodies.
