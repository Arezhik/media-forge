# Changelog

All notable changes to MP4SubRip. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the shipped app bumps the version in the same PR with `scripts/bump-version.sh patch|minor|major`, which also adds 1 to the build number and adds a stub section here. Fill it in with one line per user-visible change, under Added, Changed, Fixed, or Removed, with the PR or issue number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.3.1] - 2026-12-29 (build 22)
### Fixed
- Extract the UI into a macOS-only MP4SubRipUI library for the MediaForge embed. (#213)

## [1.3.0] - 2026-12-05 (build 21)
### Added
- Hard drives and network volumes are read one file at a time, so a parallel batch does not thrash a slow disk. (#14)

## [1.2.0] - 2026-12-03 (build 20)
### Added
- mp4subgen writes synthetic tx3g MP4 and discrete c608 MOV fixtures with multi-line cues, plus an optional expected SRT. (#82)

## [1.1.2] - 2026-12-01 (build 19)
### Fixed
- TODO: one line per user-visible change, with the PR or issue number.

## [1.1.1] - 2026-11-30 (build 18)
### Fixed
- UI tests now open the real main window reliably. A shared presenter in MediaForge activates the app and brings the main window forward under `--uitesting` only. Window restore is off for test launches only, and the tests wait for the window by its identifier (#67).
- Clicking the Dock icon with no window open now reopens the main window (#67).

## [1.1.0] - 2026-11-28 (build 17)
### Added
- File, Edit, and Queue menus, keyboard shortcuts, and a row context menu for queue actions (#28).
- Settings has a Concurrency stepper from 2 to 8. Parallel mode extracts that many files at once. The choice is remembered, shown in the debug-log header, and used on the next run (#29).
- Settings has an Always include language code toggle, off by default. On, a single extractable track is named Movie.eng.srt instead of Movie.srt. The choice is remembered, shown in the debug-log header, and used on the next run (#29).

## [1.0.0] - 2026-11-26 (build 16)
### Changed
- First 1.0.0 release. The app is in active use. No feature changes in this version bump.

## [0.9.2] - 2026-11-26 (build 15)
### Changed
- The "About N left" ETA sentence now comes from shared MediaCore wording. The estimate itself is unchanged (#7).

## [0.9.1] - 2026-11-26 (build 14)
### Changed
- File intake, drops, open panels, Show in Finder, the tool picker, and debug-log export use shared MediaCore and MediaUI helpers. Behavior is unchanged (#6).

## [0.9.0] - 2026-11-26 (build 13)
### Changed
- The minimum system is macOS 15. macOS 14 is no longer supported (#1).

## [0.8.2] - 2026-11-26 (build 12)
### Changed
- ffmpeg is found and run through the shared MediaCore tool locator and runner. Behavior is unchanged (#5).

## [0.8.1] - 2026-11-26 (build 11)
### Changed
- The debug log, progress throttle, and UI-test fixture helper now live in MediaForge. Behavior is unchanged (#4).

## [0.8.0] - 2026-11-25 (build 10)
### Added
- Mode, on the bottom bar, is One at a Time (the default) or Parallel. Parallel extracts up to four files at once, and at least two. The choice is remembered and locked during a run. Files added during a run join that run. Two jobs cannot write the same name: Skip and Add a number treat a reserved path as already there, and Overwrite waits for it (#12).
- While a run is going, the bar shows how many files are complete and extracting, a determinate bar, and an ETA once the estimate is stable. The toolbar subtitle matches. The Dock badge is how many files are left, and it clears when idle, finished, or stopped (#13).
- A finished run shows the outcome, a full bar, and how many .srt files were saved (files that already existed are called out and not counted as saved), plus Show in Finder. Adding files or Clear Processed returns the bar to idle (#14).

### Fixed
- Show in Finder selects one .srt, or opens each output folder when there are several, so Finder no longer stretches a window to the desktop (#14).

### Changed
- Stop cancels every in-flight file, deletes a half-written .srt, and the bar says how far the run got, with no full bar and no Show in Finder (#12, #14).

## [0.7.0] - 2026-11-25 (build 9)
### Added
- Files are probed when they join the queue, so language, closed-caption, and image-subtitle chips show before Extract. A file with no text subtitles, or only image subtitles, is marked right away and is not started (#7).
- Save to, under the queue, writes every .srt into a chosen folder and remembers the last three folders. It is disabled while extracting (#9).
- Failed rows can be retried. Clear Processed leaves failures in the list; hold Option, or choose Clear All Finished, to remove them too. Rows can be removed, revealed, and opened from the table (#10).

### Changed
- When the .srt is already there and Skip is selected, the row says Done · skipped (exists). Overwrite and Add a number are unchanged, and nothing asks in the middle of a batch (#8).

## [0.6.1] - 2026-11-14 (build 8)
### Fixed
- A line of only spaces or tabs inside a subtitle no longer splits the cue in the written .srt.

## [0.6.0] - 2026-11-11 (build 7)
### Added
- Settings can find ffmpeg automatically or use a copy you choose. A missing chosen copy is reported and is not replaced by another ffmpeg (#36).

### Fixed
- Extract Subtitles enables again after Stop, once the cancelled file finishes cleaning up (#39).

## [0.5.0] - 2026-11-10 (build 6)
### Added
- Extract Subtitles (⌘↩) runs the queue and becomes Stop (⌘.) while a file is extracting. Adding files waits until then. Stopped rows go back to Pending (#6).
- A failed row shows Failed and the reason, with the full message in a tooltip and Show Error…. Skipped rows stay gray (#5).

### Changed
- The window opens at 900×600. The open button is Add Files (⌘O). Adding a file that is already queued highlights that row (#3).

## [0.4.1] - 2026-11-10 (build 5)
### Fixed
- ffmpeg SRT cues that packed several captions together break onto their own lines, overlapping captions share one timeline, and a last cue shorter than one second stays up a little longer (#32).

## [0.4.0] - 2026-11-09 (build 4)
### Added
- The app icon is the Page design: a light silver rounded body, a blue play tile, and subtitle pages. Small sizes drop the back page (#31).

## [0.3.0] - 2026-11-09 (build 3)
### Added
- Discrete EIA-608 closed captions (`c608`) are extracted to .srt with ffmpeg. CEA-708 and captions that live only in the video are still reported and skipped. A closed-caption file is skipped when ffmpeg is missing (#27).

## [0.2.0] - 2026-11-06 (build 2)
### Added
- Dropping an MP4 extracts its text subtitles (tx3g) to .srt. One track is `Movie.srt`; several languages are `Movie.eng.srt`, and a forced track is marked. Bitmap subtitles, closed captions, and DRM-protected files are reported and skipped (#2).

## [0.1.0] - 2026-11-04 (build 1)
### Added
- Project created with new-mac-app.sh: queue window with drag and drop, Settings, and Help > Export Debug Log.
