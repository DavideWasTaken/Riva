# Validation

[Overview](../README.md) · [Source contracts](sources.md)

## Parser checks

Run from the repository root in an isolated Python environment.

```sh
python3 -m pip install playwright
python3 -m playwright install chromium
python3 Tests/catalog.py
```

These fixtures exercise the exact bundled JavaScript with a detached browser document. They use no live catalog. Chromium coverage does not certify Apple's WebKit, signing or device playback.

## Apple builds

Use Xcode 26 or newer. These builds do not need signing credentials.

```sh
bash scripts/build.sh
bash scripts/build.sh mac
```

## Device checklist

- On a fresh iPhone install, launch offline. Check for a short centered message, **+** at the top right and the bottom tabs. Tap **+**, then close the import sheet and confirm the message remains visible.
- Open **Sources**. Check that the channel list and preferences are available and the privacy panel is gone.
- Tap **Search** with an empty library and again after importing titles. Check that you can tap the search field and type without scrolling, including when you leave the tab and return.
- Open a channel in **Sources**, choose a title and save it. Back should show that channel once, then the list of sources. Repeat with a second channel and change its preferred player. Check that the first channel keeps its original preference.
- Test two search endpoints with one unavailable. Confirm that local matches stay visible and **Retry** works. An empty successful search should produce a different message.
- Compare two cards that resolve to one HTML document and an unrelated title with the same name. The confirmed pair should share bookmarks and progress. The unrelated title should remain independent.
- Go online and import an authorized direct MP4 and a supported catalog. Check that the Home grid replaces the message and contains only titles from those sources.
- Play a video, close it partway through and reopen it to check resume. Use an imported series with multiple seasons to test season selection.
- Switch servers in a multi-link episode. Verify the episode and position stay the same. Let the episode finish, cancel the countdown, then test automatic progression across a season boundary. Repeat with autoplay disabled.
- Use a test page that creates an HTML5 video with an HTTPS URL in JavaScript. Check that the script stays inactive during import and when opening the title. Tap **Play** and confirm that the video opens in the native player, with no browser or duplicate audio. Check that resume still works.
- Use a labeled fullscreen test frame with a video that waits for a tap. Verify that **Open player** appears only after native lookup fails, and that the video stays paused until you tap its control. Check that only the player is visible and the close button works.
- Repeat with an iframe using a deferred source and a clearly labeled play button that creates the video on demand. Verify that the player waits for your tap and that a compatible video resumes from its saved position.
- Add a trailer and test links that try to open new windows or navigate the parent and child. Confirm that the selected player remains in place. Simulate a denied response and a verification challenge and confirm that the player stays closed. Check that temporary cookies do not reach the media request or a new session.
- Save and remove a title. Switch the app between Italian, English and System. Quit and reopen.
- Refresh in airplane mode. Confirm that cached titles remain available and failed sources are marked.
- Remove all channels. Confirm the centered message returns on Home.
- For an upgrade from 0.1.0, check that imported channels, bookmarks and progress survive while old sample titles disappear from Home, Saved, search and viewing history.
- Check dark mode, larger text, Reduce Transparency and landscape video controls.

## Simulator smoke test

After building for iOS Simulator, run `bash scripts/simulator.sh` on a clean simulator host. The script installs the debug build on an available iOS 26 iPhone simulator and copies [playback.mp4](../Tests/Fixtures/playback.mp4) into the app's data container. This test clip stays outside the app bundle and never appears in the library.

The test runs the catalog parser in WebKit, checks episode data, alternate links, cyclic pages, HLS, error messages and library serialization, then waits for AVPlayer's playback clock to advance. The test hook only compiles for debug simulator builds. The CI job saves a short-lived Home screenshot.
