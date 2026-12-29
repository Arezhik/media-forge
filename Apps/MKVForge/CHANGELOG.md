# Changelog

All notable changes to MKVForge. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions: [Semantic Versioning](https://semver.org/), MAJOR.MINOR.PATCH.

Every merged PR that changes the shipped app bumps the version in the same PR with `scripts/bump-version.sh patch|minor|major`, which also adds 1 to the build number and adds a stub section here. Fill it in with one line per user-visible change, under Added, Changed, Fixed, or Removed, with the PR or issue number. Docs-only and CI-only PRs don't bump.

## [Unreleased]

## [1.4.2] - 2026-12-28 (build 22)
### Fixed
- Changed: MKVForge UI can run embedded in MediaForge's MKV Tools (#212)

## [1.4.1] - 2026-12-27 (build 21)
### Fixed
- The main window, settings, and menus now come from the macOS-only MKVForgeUI library. Standalone MKVForge looks and works the same. (#212)

## [1.4.0] - 2026-12-05 (build 20)
### Added
- Hard drives and network volumes are read one file at a time, so a parallel batch does not thrash a slow disk. (#14)

## [1.3.0] - 2026-12-01 (build 19)
### Added
- While one file is muxing, MKVForge checks the next file. Settings › Experimental, the last section, has "Two files at a time" (off by default). On runs two files at once and never more. Off still runs one file at a time. The switch locks while a scan or a batch is running, and changing it does not clear the queue (#75).

## [1.2.1] - 2026-11-30 (build 18)
### Fixed
- UI tests now open the real main window reliably. A shared presenter in MediaForge activates the app and brings the main window forward under `--uitesting` only. Window restore is off for test launches only, and the tests wait for the window by its identifier (#67).
- Clicking the Dock icon with no window open now reopens the main window (#67).

## [1.2.0] - 2026-11-28 (build 17)
### Added
- Settings has a Cancel section, after Scanning and before When a batch finishes, with "Cancel stops the current file immediately" (off by default). On, Cancel stops at once: it kills the current mkvmerge, deletes the temp file and the partial output, keeps finished files, and puts the stopped row back to Ready. There is no confirm dialog. Files that have not started go back to Ready either way. Changing the switch during a batch applies to the next Cancel only (#57).
### Changed
- While a batch runs, holding Option relabels Cancel to Force Cancel (setting off) or Finish Current (setting on), and that click uses the other behavior. Option-Command-period and Option-Esc do the same. The bottom bar says "Stopping …" during an immediate stop. Command-Q during that stop still shows the quit alert (#57).

## [1.1.0] - 2026-11-27 (build 16)
### Added
- Settings: Scan child folders (off by default). When on, Split and Remux look through subfolders of the Source, Video, and Audio folders. Hidden folders and package or bundle directories are skipped. Finished files stay flat in Output. Two files with the same base name are one Issue (`Duplicate name in <Role> folder`). Changing the switch clears both queues, and the switch stays locked while a scan or a batch is running (#19).

## [1.0.0] - 2026-11-26 (build 15)
### Changed
- First 1.0.0 release after Mac testing. No feature changes in this version bump (#13).

## [0.8.5] - 2026-11-26 (build 14)
### Changed
- The "About N left" ETA sentence now comes from shared MediaCore wording. The estimate itself is unchanged (#7).

## [0.8.4] - 2026-11-26 (build 13)
### Changed
- Folder and file pickers, Show in Finder, the tool picker, and debug-log export use shared MediaUI helpers. Behavior is unchanged (#6).

## [0.8.3] - 2026-11-26 (build 12)
### Changed
- mkvmerge and mkvextract are found and run through the shared MediaCore tool locator and runner. Behavior is unchanged (#5).

## [0.8.2] - 2026-11-26 (build 11)
### Changed
- The debug log, progress throttle, and UI-test fixture helper now live in MediaForge. Behavior is unchanged (#4).

## [0.8.1] - 2026-11-25 (build 10)
### Fixed
- After Cancel, starting the queue again keeps Done and Done · warning rows finished and unchecked. Only the remaining Ready rows run, and the summary counts that new run (#30).
- Show in Finder opens a normal-sized window. One file is selected; several files open the Output folder with nothing selected. A missing file still shows an alert and does not open Finder (#31).

## [0.8.0] - 2026-11-24 (build 9)
### Added
- While a batch runs, the caption under the progress bar shows about how long is left, such as "About 2 minutes left" (#23).
### Fixed
- That caption no longer flashes only as the next file starts. It stays up while the file is muxing (#23).

## [0.7.0] - 2026-11-24 (build 8)
### Changed
- Split requires only an audio track. A source with no subtitles, no chapters, or neither stays Ready and warns (`No subtitle tracks found`, `No chapters found`). A source with no audio track is still an Issue and is not split (#42).

## [0.6.0] - 2026-11-24 (build 7)
### Added
- Show Ready, a bottom-bar toggle in Split and Remux (off by default, not remembered). It hides Issue rows in the table. Ready, Done, Done · warning and Failed stay visible, and the summary, Scan and Run still use the full queue (#48).

## [0.5.0] - 2026-11-21 (build 6)
### Added
- Remux: Match on MKA Name (Settings, on by default). A video pairs with an MKA when its name starts with the MKA's name, ignoring case; collisions show as Ambiguous match with a Choose Match picker; picks clear on re-scan, folder or setting change (#33, supersedes #16).

## [0.4.1] - 2026-11-20 (build 5)
### Added
- The MKVForge app icon in the Dock, Finder and About window: Design Bot's Track Clamp, an orange `.mkv` track and a purple `.mka` track joined by a steel clamp ring on a crimson plate, with hand-tuned 16 and 32 pt art.
### Changed
- `App/MKVForge.xcodeproj` is now generated by XcodeGen 2.48.0 from `App/project.yml` (its first regeneration, so every object ID changed). `App/project.yml` keeps project-wide settings under `base:` and no longer creates intermediate groups (L33).

## [0.4.0] - 2026-11-20 (build 4)
### Added
- The app window (#5): a Split | Remux mode switch, remembered folder pickers, Scan with a `Scanning… N of M` count (Esc stops it and keeps the previous rows), the queue table with checkboxes and each file's status and reason, Split/Remux and Cancel in the toolbar, the bottom bar summary and progress, Show in Finder, and the MKVToolNix-not-found banner. Keys: ⌘↩, ⌘R, ⌘., Esc, ⌘1, ⌘2 and Space.
- Quitting or closing the window during a batch asks first (#5): Finish Current File, Quit, or Cancel. Closing the window quits MKVForge.
- Settings (#5): choose a specific mkvmerge or go back to the automatic search, and turn the batch-finished notification and Dock bounce on or off (both on by default, only when MKVForge is in the background).
### Changed
- Remux accepts full MKVs in the Video folder (#5): a video file with audio or subtitle tracks is Ready with `Uses video only, ignores …` instead of an Issue, and only its video track is used.
- A chosen mkvmerge that's missing or doesn't run shows "Can't run this mkvmerge" in the window and Settings, with no fallback to the automatic search (L15). Settings lists the real search order.
- CI ad-hoc signs the app before zipping it, so testers' copies can post notifications.
- A Remux scan right after a Split no longer flags the new `.mka` files as still changing (#5, L32). Files copied in by hand keep the one-minute rule.
### Removed
- The unused `skipped` status and `CommandFlags.canClearFinished` in the core package.

## [0.3.0] - 2026-11-19 (build 3)
### Added
- Running Split and Remux in the core package (#3): one file at a time with the installed mkvmerge, exit 0 = Done, 1 = Done · warning, 2 = Failed, and the batch keeps going after a failure. Output goes to a hidden temp file that is renamed only on success and never replaces an existing file. Each file is re-checked right before it runs. Cancel finishes the current file, then stops. Per-file reasons and the batch summary use the layout contract's text. Nothing in the app window changes until the App UI phase (#5).
### Changed
- AGENTS.md, README.md and docs/LESSONS.md L19: never hand-edit project.pbxproj; App/project.yml plus `xcodegen generate` is the source of truth. AGENTS.md: existing output is never overwritten. docs/LESSONS.md: L28 and L29.

## [0.2.0] - 2026-11-18 (build 2)
### Added
- Scanning and checks for Split and Remux in the core package (#2): top-level folder scan, exact base-name pairing, every validation rule from docs/scaffold.md, `mkvmerge -J` parsing, and the Split and Remux command builders. Nothing in the app window changes until the App UI phase (#5).
### Changed
- `scripts/bump-version.sh`, README.md and AGENTS.md: `major` means a major enhancement or breaking change, not a new phase.

## [0.1.0] - 2026-11-18 (build 1)
### Added
- Project created with macos-swift-app-boilerplate.sh (#1): hybrid layout, CI with the universal macOS build, one placeholder window that shows whether mkvmerge was found, Settings, and Help > Export Debug Log. No drag and drop or Open… (folders come from Choose… buttons in a later phase).
