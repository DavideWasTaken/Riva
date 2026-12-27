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

- Launch with networking disabled. Open Capo Faro and play the bundled 12-second silent clip.
- Pause after five seconds, close, reopen and confirm resume. Open A nord and change seasons.
- Save and remove a title. Switch the app between Italian, English and System. Quit and reopen.
- Import an authorized direct MP4 and a supported site together. Confirm the demo section hides on the first successful media import.
- Refresh in airplane mode. Confirm that cached titles remain available and failed sources are marked.
- Check dark mode, larger text, Reduce Transparency and landscape video controls.

## Simulator smoke test

After building for iOS Simulator, run `bash scripts/simulator.sh` on a clean test simulator host. This installs the debug build on an available iOS 26 iPhone simulator, launches the bundled parser in WebKit, checks the episode format, round-trips JSON and waits for AVPlayer's playback clock to advance. The test hook only compiles for debug simulator builds. The CI job saves a short-lived home screen preview.
