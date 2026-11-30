# Lyric Quick Look

A free, offline macOS Finder extension for previewing `.lrc` lyric files. Select a lyric file in Finder and press Space to see the lyrics and timestamps, plus the song title, artist, album, year, and cover art when available.

The preview takes its colors from the cover art: a tiny copy of the cover is sampled once, and its colors become a full background gradient for the whole preview, header and lyrics alike. When the cover's top and bottom halves have clearly different dominant colors, each half owns its end of the gradient, the way the artwork itself is laid out; otherwise the cover's two dominant colors are used. Vivid pixels weigh more in the sampling and the chosen colors get a saturation lift, so muted covers do not go muddy. Each gradient stop is adjusted until the text over it keeps strong contrast, so bright and dark covers both stay readable. A matching accent colors the timestamps, and the artwork shadow is tinted with the cover's own dark shade. Black and white covers give a monochrome theme. If there is no artwork, a simple music note tile stands in for the cover and the preview uses a default purple palette.

The header also shows the song length, from the file's `[length:]` tag when it has one, otherwise from the last lyric timestamp. Files saved in legacy encodings are read too: UTF-8 first, then Shift-JIS for Japanese lyric files, then Windows-1252.

Everything runs on your Mac. No network requests, no analytics, and your song and lyric files are never edited.

## Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel Mac (the build produces a universal binary)
- Apple Command Line Tools (`xcode-select --install`) to build

## Music folder access

The extension is sandboxed. It can always read the lyric file you select in Finder, and a standalone `.lrc` file previews fine on its own: title, artist, and album come from the tags inside the file when they are there.

To also find a matching audio file or a `cover.jpg` sitting next to the lyric file, the extension needs read-only access to the folder that holds them. The shipped `Preview.entitlements` grants read-only access to your `~/Music` folder only, which is where most libraries live. Song and lyric files are opened read-only and never modified.

If your music lives somewhere else, edit that one line in `Preview.entitlements` before building: change `/Music/` to the home-relative path of your folder, for example `/Documents/My Music/`. Then rebuild. To remove the access entirely, delete the `com.apple.security.temporary-exception.files.home-relative-path.read-only` key and its array from the entitlements file and rebuild. Previews still work; the extension just will not be able to look up neighboring audio or artwork outside the selected file.

## Build

```bash
bash build.sh
```

This compiles the app and the Quick Look extension for both Mac architectures, combines them into universal binaries, signs them locally (ad hoc signing, fine for personal use), and verifies the signature. The result is `build/Lyric Quick Look.app`.

## Install

From a release download: unzip `LyricQuickLook-1.4.zip`, move `Lyric Quick Look.app` to your Applications folder, and open it once. The app is signed locally (ad hoc), not notarized, so on first open macOS may ask you to confirm: right-click the app and choose Open.

From a build: copy `build/Lyric Quick Look.app` to your Applications folder (`~/Applications` or `/Applications`).
2. Open the app once from Finder so macOS registers the extension.
3. If Finder still shows a generic preview, open System Settings, then General, then Login Items & Extensions, then Quick Look, and enable Lyric Quick Look.
4. Try it: select `Sample.lrc` in Finder and press Space.

## Remove

1. In System Settings, then General, then Login Items & Extensions, then Quick Look, turn off Lyric Quick Look.
2. Delete `Lyric Quick Look.app` from your Applications folder.
3. Optional: run `qlmanage -r` in Terminal to reset Quick Look's cache.

Nothing else is installed. The app stores no data and leaves nothing behind.

## Testing a change

Build, install, then press Space on each file in `Tests/`:

- `Sample.lrc` in the project root: the normal case, with tags and timestamps.
- `Tests/LongTitle.lrc`: a very long title, artist, and album, plus long lyric lines. Text should wrap, not overflow.
- `Tests/NoArtwork.lrc`: no tags and no matching audio or cover. The preview should fall back to the file name and the default palette.
- `Tests/NarrowWindow.lrc`: use it in a narrow Finder window or a small Quick Look panel. The header should stay balanced and the timestamps aligned. Below about 380px the header stacks.

For artwork colors, put any `.lrc` next to a matching audio file with embedded art, or next to a `cover.jpg`, and check the header gradient and timestamp color in both light and dark mode. Try a black and white cover too: the theme should go monochrome, with gray timestamps that stay readable in both modes.

## License

MIT. See `LICENSE`.
