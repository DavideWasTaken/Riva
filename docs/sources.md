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

## When playback fails

The catalog and video may come from different servers. A title can have artwork even when its video is unavailable. Static lookup checks up to four alternatives per page, with at most eight page requests across three levels. Use **Sources** on the title or episode to choose another link when available.

Riva requires a trusted HTTPS certificate. Pages that only expose `blob:` URLs, require session cookies or wait for a click or sign-in may fail. Riva does not bypass access controls or DRM.

Catalog imports still read static markup. To support a new static format, add a minimal offline fixture to [the tests](../Tests/catalog.py) and handle that structure in the bundled parser. Avoid embedding provider URLs, personal cookies or private response bodies.
