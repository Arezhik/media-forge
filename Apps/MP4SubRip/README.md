# MP4SubRip

A native macOS app (SwiftUI, macOS 15.0 or later, universal for Apple silicon and Intel).
Add an MP4, then click Extract Subtitles. The app writes the embedded text subtitles out as .srt files.

## Use the window
- Drop files or a folder on the window, or choose **Add Files** (⌘O). Nothing starts until you click **Extract Subtitles** (⌘↩).
- Drop them on the Dock icon, or right-click a file in Finder and choose **Open With → MP4SubRip**. Files go into the window that's already open.
- **Stop** (⌘.) cancels the file that is extracting and leaves that row Pending. **Cancel All** stops the run the same way. **Clear Finished** (⌘⌫) removes finished rows from the list; it never deletes files.
- **Settings** (⌘,) holds the output options and where to find ffmpeg. Automatic uses Homebrew, or you can choose a copy.
- **Help → Export Debug Log…** saves a log to the Desktop to send with a bug report.

## Subtitles it reads
Text tracks stored as tx3g (what ffmpeg calls `mov_text` when an SRT is muxed into an MP4), and discrete EIA-608 closed captions (`c608`). One track becomes `Movie.srt`. Several languages become `Movie.eng.srt`, `Movie.spa.srt`, and a forced track is marked `Movie.eng.forced.srt`. EIA-608 is read with ffmpeg (`-map 0:s:N -c:s srt`); the debug log records ffmpeg's path and version, and whether it was found automatically or chosen in Settings. Choose a different ffmpeg in Settings when it is not the one that was found automatically. A missing chosen copy skips a closed-caption file and is not replaced by another ffmpeg. CEA-708, captions that exist only inside the video, bitmap subtitles, and DRM-protected files are reported and skipped. A closed-caption file is skipped, not crashed, when ffmpeg is missing.

## Synthetic fixtures (`mp4subgen`)

`mp4subgen` writes a short video with multi-line subtitle cues so extraction can be tried without a real movie. It needs ffmpeg. From `Apps/MP4SubRip`:

```bash
swift run mp4subgen tx3g -o Fixture.mp4 --srt
swift run mp4subgen c608 -o Fixture.mov --text "First line.\nSecond line.\n\nNext cue.\nAlso two lines." --duration 2 --srt
```

- `tx3g` muxes mov_text into an `.mp4`. ffprobe reports `codec_tag_string=tx3g`.
- `c608` muxes a Scenarist SCC file as a discrete EIA-608 track into a `.mov`. ffprobe reports `codec_tag_string=c608`. Current ffmpeg does not put that track in an MP4, so c608-in-MP4 is still an open item. Extraction with `ffmpeg -map 0:s -c:s srt` comes back uppercase.
- `c708` is not generated. Asking for it prints usage and exits non-zero. CEA-708 stays deferred.
- With no `--text`, the file gets several built-in cues, and each cue has at least two lines. In `--text`, `\n` separates lines and a blank line separates cues.
- `--duration N` is how many whole seconds each cue stays up (default 2).
- `--srt` writes the same cues as `<name>.srt` next to the media file.

## Open it in Xcode and press Run
1. Quit Xcode. In `Apps/MP4SubRip`, delete `.build` if you see one, then run `rm -rf ~/Library/Developer/Xcode/DerivedData/MP4SubRip-*`.
2. Double-click **`Apps/MP4SubRip/App/MP4SubRip.xcodeproj`**. Don't open `Package.swift`; that's the core library.
3. If Xcode asks whether to trust the project, choose Trust, and wait for the package to load.
4. Check that the scheme says **MP4SubRip** and the destination says **My Mac**, then press ⌘R.

The project is set to **Sign to Run Locally**, so no Apple Developer team is needed. If Xcode asks for one, select the MP4SubRip target, open Signing & Capabilities, and choose **Sign to Run Locally**.

### Why the project is set up this way
- The core logic is a Swift package named **MP4SubRipKit** in `Apps/MP4SubRip`, with no AppKit or SwiftUI, so `swift test` runs on Linux and in cloud agents.
- The Xcode project is in `App/`, one folder down, and has a different name from the package. Xcode's window reports the package products as missing when the two share a name and a folder.
- Debug builds only the chip in your Mac. Release builds both arm64 and x86_64.
- The app isn't sandboxed, so it can write output next to the input file.
- `App/project.yml` is an optional [XcodeGen](https://github.com/yonaskolb/XcodeGen) recipe for regenerating the project. The checked-in `.xcodeproj` is the one to open.

## Download the app that GitHub built
1. On GitHub, open **Actions** and choose the latest green **MP4SubRip CI** run (`.github/workflows/mp4subrip.yml`).
2. Under **Artifacts**, download **MP4SubRip-universal.zip** and unzip it.
3. The app isn't signed or notarized. Right-click it and choose **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says the app is damaged, run `xattr -dr com.apple.quarantine /path/to/MP4SubRip.app`.

## Versioning
The version is MAJOR.MINOR.PATCH (shown in About MP4SubRip), plus a build number that goes up by 1 on every merged PR. Bump it in the same PR as the change with `scripts/bump-version.sh mp4subrip patch|minor|major` from the repo root: patch for a bug fix or small tweak, minor for a new feature, and major for a major enhancement or breaking change (a new phase is usually minor). From `Apps/MP4SubRip`, `scripts/bump-version.sh patch|minor|major` forwards to that command. Docs-only and CI-only PRs don't bump. Each version gets an entry in CHANGELOG.md. Releases are tagged `mp4subrip-vX.Y.Z` (for example `mp4subrip-v0.8.1`).

## For developers
From `Apps/MP4SubRip`:

```bash
swift test      # the core package, on macOS or Linux
swift build
```
- `SPEC.md` has the scope and the definition of done for the current phase.
- `AGENTS.md` has the rules for coding agents. Read it before the first change.
- `scripts/bump-version.sh mp4subrip --check` from the repo root confirms the version agrees everywhere (CI runs the wrapper in `Apps/MP4SubRip/scripts/`, which calls the same script). `./scripts/verify-linux.sh mp4subrip` from the repo root runs this app's Linux checks.
- `docs/PR_TEST_CHECKLIST.md` is the template for each PR's printable test sheet.
- `TESTERS.md` is the guide for friends who test builds.
