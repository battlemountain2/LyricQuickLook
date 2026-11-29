# Lyric Quick Look

Select an LRC lyric file in Finder and press Space to see the lyrics and timestamps. The preview takes the song title, artist, album, and year from lyric tags or a matching audio file when available. It can also show embedded artwork or an image such as cover.jpg in the album folder.

This build has read-only access to the MacBook Music Library folder inside Music so it can find neighboring tracks and artwork. Previews work offline. Song and lyric files are never edited.

## Build and open

Run `bash build.sh` on a Mac with Apple Command Line Tools. Open `build/Lyric Quick Look.app` once from Finder. You can keep it in your Applications folder.

If Finder still shows a generic preview, open System Settings → General → Login Items & Extensions → Quick Look and enable Lyric Quick Look. Then try `Sample.lrc` in Finder. The app and its preview extension are signed locally for this Mac.
