# PGS2SRT v1 layout contract — v2 (Design Bot, 2026-11-30)

**Status: Draft for Arezhik, v2.** This is the app-wide layout contract for PGS2SRT. It records the current-state UI as built, and the target design for media-forge #33 (a visual-only refresh of the queue window, taken from the 2026-10-28 #8 mockups and reconciled with everything added after those mockups). **v2 incorporates Arezhik’s answers of 2026-11-30 to the five open questions, as relayed by macOS Dev (test).** Settings and Review already have approved feature contracts; #33 does not reopen their locked behavior. Arezhik’s five answers are treated as decided. This v2 is the contract to implement against; the 30 Nov v1 file is superseded.

**What I worked from.** The macOS Dev (test) brief of 2026-11-30, including its current-UI inventory (media-forge origin/main, head 851e9d9, after PGS2SRT #60); Arezhik’s five answers of 2026-11-30, relayed by macOS Dev (test); the public text of media-forge #33 and closed pgs2srt-uniMac #8; the two 2026-10-28 #8 mockup PNGs, fetched from the public GitHub raw URLs (not from any local repo tree); my own PGS2SRT decisions in notes.md and in the already-delivered feature work (Phase 2 Review / Option A, 2026-11-10 cue-row flag, 0.3.0 MKV multi-track and batch QoL, 11 Nov Settings redesign, 28 Nov #35 OCR-retry addendum); the MKVForge v1 layout contract as the format model; my 30 Nov v1 contract and mockups; and my Apple HIG cache. **I did not read the repo, any projects/ or repos/ tree, any app file, or any PR code** (including the Settings, Review and queue sources the brief cites). Anything about the current UI that I cannot confirm without code is listed under Assumptions.

**Scope and limits.** Layout and visual design only. No code, no GitHub writes, no implementation PR. #33 itself must not change behavior, identifiers that tests rely on, or menu availability of toolbar actions. Locked Settings and Review behavior (notification wording and when-to-notify, sticky Problems membership, OCR-retry copy, track-picker rules) is not reopened, except to fit those elements into the new queue look. The drawing is macOS 13-safe; it does not depend on macOS 26 Liquid Glass. #36 is monitor-only: the Review scope control stays a segmented Picker. Unmerged diagnostic PR #64 must not appear in the UI.

---

## Decided by Arezhik on 2026-11-30 (per macOS Dev (test))

These five answers replace the open questions in the 30 Nov v1 contract. They are decided. The optional Settings items in §10 stay optional and are not part of this decision.

1. **Toolbar: plain, no capsule.** Use standard toolbar items (Open…, Cancel All, Clear Finished, Settings…) in a normal macOS 13-safe toolbar. Do not use a custom capsule group and do not use Liquid Glass APIs.
2. **App name in the title bar only.** Drop the large in-window “PGS2SRT” heading. The window title bar says PGS2SRT. The content header is the one-line hint, with spacing recast for a hint-only header.
3. **Header hint copy** stays the current, accurate line: “Drop Blu-ray .sup files, .mkv files, or a folder. Each file becomes an .srt subtitle.”
4. **Export Debug Log** lives in the Help menu only. It is not in the footer. The footer keeps the settings summary and the 0.3.0 batch line (or the drop / empty hint).
5. **Default queue size is 720 × 560 pt.** The minimum stays 560 × 420 pt.

**No new open questions** need an answer before #33 can start. The optional Settings items in §10 remain optional polish.

## Mockups (2× PNG, 1360 × 900 pt canvas; target queue window 720 × 560 pt)

Twelve PNGs, six screens in light and dark, in `mockups-v2/`. These are the v2 target drawings (plain toolbar, hint-only header, no footer debug log, 720 × 560). Numbered badges, the pointer, and the blue “versus #8” notes are annotations, not UI. File names, paths, counts and error strings are illustrative. All screens show the #33 target, not the current window.

| Screen | What it shows | Light | Dark |
|---|---|---|---|
| Empty drop | Dashed drop well, dimmed Cancel All and Clear Finished, empty-state footer | [empty-drop light](mockups-v2/2026-11-30_pgs2srt_empty-drop_light.png) | [empty-drop dark](mockups-v2/2026-11-30_pgs2srt_empty-drop_dark.png) |
| Converting and waiting | Determinate bar with n/total, Clear Finished dimmed, no ✕ on active rows | [converting-waiting light](mockups-v2/2026-11-30_pgs2srt_converting-waiting_light.png) | [converting-waiting dark](mockups-v2/2026-11-30_pgs2srt_converting-waiting_dark.png) |
| Finished row hovered | Reveal in Finder + reserved ✕, failed and skipped rows, Clear Finished enabled | [hover-finished light](mockups-v2/2026-11-30_pgs2srt_hover-finished_light.png) | [hover-finished dark](mockups-v2/2026-11-30_pgs2srt_hover-finished_dark.png) |
| Multi-track | Parent with Tracks: 2 of 5 (disabled while converting), indented sub-rows | [multi-track light](mockups-v2/2026-11-30_pgs2srt_multi-track_light.png) | [multi-track dark](mockups-v2/2026-11-30_pgs2srt_multi-track_dark.png) |
| Awaiting review | Prominent Review, disabled Reveal, green Done with “OCR failed” and “to check” badges | [awaiting-review light](mockups-v2/2026-11-30_pgs2srt_awaiting-review_light.png) | [awaiting-review dark](mockups-v2/2026-11-30_pgs2srt_awaiting-review_dark.png) |
| Intake banner | Info banner under the header, restyled, behavior unchanged | [intake-banner light](mockups-v2/2026-11-30_pgs2srt_intake-banner_light.png) | [intake-banner dark](mockups-v2/2026-11-30_pgs2srt_intake-banner_dark.png) |

---

## 0. How to read this contract

- **Current-state** (§2, §4, §5, §6) is a baseline of what is already built, taken from the brief’s inventory and from my earlier feature contracts. It is not a description of the 2026-10-28 #8 mockups, and it is not an instruction to restyle Settings or Review in the #33 PR.
- **Target design for #33** (§3) is the queue-window restyle, as revised in v2 for Arezhik’s 30 Nov answers. Visual only. Every existing action keeps its behavior: Open, Cancel All, Clear Finished, Settings, Reveal, hover ✕, Review, the track picker, drop, menus and shortcuts. Export Debug Log remains available in the Help menu; it is no longer a footer control.
- **Optional polish** (§10) is marked as such and is not required to start the queue-window PR.
- Where the brief is silent, the target follows the MKVForge queue patterns: a list (not a new table for PGS2SRT, which is already a file list), Issue-style status on the row, **no ETA**, and a bottom bar for the settings summary, the batch line and trailing utility actions.

---

## 1. App windows and sizes

PGS2SRT has three scenes. Only the queue window’s typography, spacing and chrome change in #33.

| Window | Current (as built) | #33 target |
|---|---|---|
| Queue (main WindowGroup) | Default 720 × 520 pt, minimum 560 × 420 pt | Default **720 × 560 pt** (decided 30 Nov), minimum 560 × 420 pt |
| Review (WindowGroup id "review", for UUID) | Default 1080 × 720 pt, minimum 900 × 560 pt | Unchanged |
| Settings (window identifier pgs2srt.settings) | Width 540–760, opens 620. Height reported as a 560 / 620 / 760 frame (see §4). Miniaturize and zoom visible but disabled. `.windowResizability(.contentSize)`. Last pane restored. | Unchanged for #33 |

The queue window remembers size and position (system default). Drop and Open With land in an existing queue window when one is open. Background is `windowBackgroundColor`.

---

## 2. Current-state: queue window

Top to bottom: toolbar, header, optional intake banners, empty-drop or the queue list, footer. File drops are accepted on the whole window; a 3 pt accent rounded-rect overlay appears while the window is targeted.

**Toolbar (as built).** A plain `ToolbarItemGroup`, not a unified capsule: Open…, Cancel All (disabled when there is no cancellable work), Clear Finished (disabled when nothing can be cleared), Settings…. The same four actions are in the File menu: Open… ⌘O, Cancel All ⌘., Clear Finished ⌘⌫ only while a Review window is not key (so Delete Cue can use ⌘⌫ there).

**Header (as built).** Title “PGS2SRT” in title2, semibold, and the secondary hint “Drop Blu-ray .sup files, .mkv files, or a folder. Each file becomes an .srt subtitle.” Horizontal padding 20, top 16, bottom 12.

**Intake banners.** Identifier `intakeBanner`. Info icon, message, borderless Dismiss. Not in the #8 mockups; behavior is kept.

**Empty drop.** Identifier `emptyDrop`. `captions.bubble` symbol, “Drop .sup or .mkv files, or a folder” (or “Drop to convert” while targeted), a secondary line about Open… and MKV PGS tracks, dashed rounded rect. Not in the #8 mockups.

**Queue list.** `ScrollView` + `LazyVStack` with a divider after every parent row. Padding 12 / 4. Each parent is `QueueRow` (identifier `queueRow`). If an item has two or more tracks, `TrackSubrow`s stack under it (no identifier on the sub-row today).

**QueueRow (as built).** Headline file name; caption-secondary folder path with middle truncation; trailing actions; status line; optional progress. Padding 8 / 6. Selection highlight is accent at 16% opacity; hover is primary at 8% via an AppKit tracking area (`RowHover`), because SwiftUI `onHover` fails when the pointer moves onto the ✕. Single click selects; double-click opens Review (Option = new window) when a review summary exists and the row is not a multi-track parent. Context menu: Review, Review in New Window, Reveal in Finder, Cancel.

**Row actions (as built).** Active → small Cancel. Otherwise, if a review summary exists → Review (bordered prominent when `prominentReview`) plus Reveal in Finder (disabled with help “Save the .srt before revealing…” when `canReveal` is false). Done without a summary → Reveal only. Removable rows (done, awaitingReview, failed, cancelled, skipped) also get the hover ✕ (`xmark.circle.fill`, label “Remove”). The control stays in the layout at opacity 0 when not hovered so Reveal does not shift — this already matches the #8 placement rule.

**Progress (as built).** Determinate `ProgressView` plus monospaced `completed/total` (minimum width 72, trailing) while converting with a known total; a small indeterminate spinner labeled “Reading” or “Extracting” otherwise. No ETA.

**Status copy and color (as built).** Waiting / Extracting… / Converting / Reading… / skipped / cancelled → secondary (gray). Failed → red (the raw error; an MKVToolNix download URL in the string is a tappable link). Done → system green, “Done · N cues · filename.srt”, plus “N [OCR failed]” when unrecognized cues exist; turns primary if the review summary `needsWriting`. Awaiting review → primary, “Ready to review · N cues · not saved yet”. Optional trailing badge: red “OCR failed” or orange “to check”.

**Multi-track (as built, 0.3.0).** A “Tracks: N of M” popover button (disabled once converting) with checkboxes, “Select All” / “Select None”, and a “saves …” preview (`TrackPickerPopover`, 320 pt wide). Shown when Settings “Choose subtitle tracks for each MKV” is on and there are two or more listed tracks. The rollup line uses the existing rule (failure pieces red, otherwise secondary). Only Cancel shows on the parent while it is active; Review / Reveal / ✕ live on sub-rows. Sub-rows indent 28 pt, show language plus Forced/Default/name, and use the label “Remove This Track” on the hover ✕.

**Footer (as built).** Leading, callout secondary: `settingsSummary` (`language · next to the source file or path · N pictures at a time` plus optional “ · Experimental italics on”, identifier `settingsSummary`, 2-line middle truncate). Under it, either a batch finish line (`batchLine`: green check or red warning plus text, identifier `batchLine`) or “Drop more files to add them.”; when the list is empty, “The .srt is written next to the file unless Settings says otherwise.” Trailing borderless small Export Debug Log (help: “Save a debug log on the Desktop to send to the developer”). The debug-log button and the batch line are post-mockup.

Much of the row typography, status colors, hover highlight, reserved ✕ slot, dividers, footer summary and header title are already in the app. What is not yet there is the tighter, even spacing and the single rounded unified-toolbar group.

---

## 3. Target design for #33: queue window

Visual restyle only. Identifiers, enablement, menus, shortcuts, drop, Review entry, the track picker and all copy rules in §2 stay.

### 3.1 Toolbar — plain standard items, no capsule

**Decided by Arezhik on 2026-11-30, per macOS Dev (test): keep the plain toolbar with no capsule.**

- Use a normal macOS 13-safe toolbar with **standard, separate items**: Open…, Cancel All, Clear Finished, Settings…. Traffic lights and the window title **PGS2SRT** sit in the title bar (about 52 pt). A unified style is fine on 13 if it still presents these as ordinary ungrouped toolbar items. Do **not** wrap them in a custom capsule, do **not** join them with hairline separators in one rounded group, and do **not** call macOS 26-only Liquid Glass APIs.
- This is a deliberate departure from the #8 rounded group and from the v1 recommendation. The four actions stay the same; only the grouping treatment is rejected.
- Disabled items (Cancel All, Clear Finished) use the standard disabled appearance. Enablement rules do not change.
- Implementation sketch: a `ToolbarItemGroup` (or four standard `ToolbarItem`s) of the existing text actions, not a custom capsule `HStack` and not a segmented picker (these are independent commands, not a mode).
- Every toolbar item remains in the menu bar, with the same shortcuts and the same Clear Finished / Delete Cue sharing of ⌘⌫.

### 3.2 Header — hint only

**Decided by Arezhik on 2026-11-30, per macOS Dev (test): the app name is in the title bar only. Drop the large in-window “PGS2SRT” heading. Keep the MKV-inclusive hint.**

- There is **no** in-window title. Do not leave an empty title slot. The content header is a single hint line under the toolbar.
- Horizontal inset **16 pt** (the same inset as the list, banners and footer). Padding above the hint **14 pt**, below it **12 pt**. Hint typography: 13 pt regular, secondary, line-height about 1.4. It may wrap to a second line at the minimum width; at the default 720 pt it fits on one line.
- Hint copy stays the current MKV-inclusive sentence: “Drop Blu-ray .sup files, .mkv files, or a folder. Each file becomes an .srt subtitle.” Do not revert to the #8 wording that omitted “.mkv files”.

### 3.3 Intake banners

- Keep the behavior and the identifier `intakeBanner`.
- Place the banner under the header and above the list or the empty well.
- Restyle: 16 pt horizontal inset, 8 pt rounded rect, a light information tint and a 0.5 pt information-colored stroke — not a warning banner. Info icon, message, borderless Dismiss.
- Not in the #8 mockups; designed into the target (see the intake-banner mockups). Exact message strings are unchanged (A6).

### 3.4 Empty drop

- Keep the identifier `emptyDrop` and the current titles: “Drop .sup or .mkv files, or a folder”, or “Drop to convert” while targeted.
- Same visual language: a dashed 10 pt-rounded well at 16 pt insets, a `captions.bubble` symbol, a 15 pt semibold title and a 12.5 pt secondary line about Open… and that PGS2SRT reads PGS tracks from MKV files itself. The secondary sentence in the mockups is a slight polish of the current meaning; keep today’s wording if it already says the same thing (A7).
- Not in the #8 mockups; designed here (see the empty-drop mockups).

### 3.5 Queue list and rows

- `ScrollView` + `LazyVStack`. Hairline dividers inset 16 pt (or edge-to-edge with a 16 pt inset, matching the #8 thin dividers).
- Row horizontal inset **16 pt**, vertical padding **8 pt**. Sub-rows indent **28 pt** from the parent’s leading inset (unchanged).
- **File name:** 13 pt semibold, tail truncation.
- **Folder path:** 11 pt secondary, **middle** truncation. `.help` can show the full path.
- **Status:** 13 pt, on the line below the path. Color per §3.6. Optional trailing word badges on the same line.
- **Hover:** primary at 8% opacity, full-row highlight. Keep the AppKit tracking area so hover does not break on the ✕.
- **Selection:** accent at 16% opacity. Single click selects.
- Double-click, Option-double-click, ⌘R and the context menu are unchanged.

### 3.6 Status copy and color

Unchanged copy and color rules, now in the tighter row. Color is never the only signal (HIG: convey information with more than color alone); the words, and the word badges, carry the state.

| State | Color | Copy |
|---|---|---|
| Waiting, Extracting…, Converting, Reading…, skipped, cancelled | secondary (gray) | Existing words |
| Failed | system red | The raw error. An MKVToolNix URL in the string stays a tappable link. |
| Done (saved) | system green | “Done · N cues · filename.srt”, plus “N [OCR failed]” when unrecognized cues exist |
| Done, needs writing | primary | Same Done copy, primary instead of green |
| Awaiting review | primary | “Ready to review · N cues · not saved yet” |

Trailing badges, when present: red “OCR failed” (a count may be included, for example “2 OCR failed”) and orange “to check”. These already shipped; they are not redesigned, only fitted to the row.

Parent rollup for a multi-track file is unchanged: failure pieces red, otherwise secondary.

### 3.7 Progress — no ETA

- While converting with a known total: a **full-width** 4 pt determinate bar under the status, with monospaced, tabular-nums `n/total` on the right, minimum width 72 pt, trailing aligned. This is the #8 “full-width progress bar with an n/total count on the right.”
- Otherwise: a small indeterminate spinner and the existing “Reading” or “Extracting” label. Switch to the determinate bar once the total is known (HIG). Do not switch between a circular control and a bar in a way that jumps the row.
- **No ETA**, consistent with MKVForge. Do not add a time-remaining caption in #33.
- Cancel remains on the active row (HIG: when it is feasible, let people halt processing).

### 3.8 Row actions, hover and the reserved ✕

Unchanged rules, tighter spacing:

- Active (waiting or converting): small Cancel. No hover ✕.
- Removable (done, awaitingReview, failed, cancelled, skipped): reserved trailing slot, 18 pt, `xmark.circle.fill`, opacity 0 until hover, so Reveal does not move. VoiceOver label stays “Remove” on a parent and “Remove This Track” on a sub-row.
- Review and Reveal rules, including `prominentReview` and disabled Reveal with the existing help, stay as built.
- Removing a row never deletes the .sup or the .srt on disk. No confirmation. Clear Finished still removes every removable row and leaves converting and waiting rows in the list.

### 3.9 Multi-track parent and sub-rows

The 0.3.0 structure is reused, not redesigned, and is drawn in the new look (the #8 mockups predate it):

- One parent per source file, always-expanded indented sub-row per selected track.
- “Tracks: N of M” on the parent, disabled once converting. Popover, width, checkboxes, Select All / Select None, “saves …” preview and the “0 checked = skipped” rule are unchanged. The default-rule control (“all English” / “all PGS”) stays out, as decided in 0.3.0.
- While the parent is active, only Cancel shows on the parent. Review, Reveal and the hover ✕ live on the sub-rows.
- ⌘R and double-click open Review on a sub-row, not on the multi-track parent. The Review window title still names the track.

### 3.10 Footer — settings summary and batch line only

**Decided by Arezhik on 2026-11-30, per macOS Dev (test): Export Debug Log goes in the Help menu only. Remove it from the footer.**

A bottom bar with a top hairline, 9–10 pt vertical padding, 16 pt horizontal inset, minimum about 44 pt. With the trailing button gone, the summary uses the full width of the bar.

- **First line:** `settingsSummary`, 12 pt (callout) secondary, 2-line middle truncate. Identifier unchanged.
- **Second line:** `batchLine` when a batch has a finish summary (green check or red warning plus the existing text and counting rules from the 0.3.0 #20 decision). Otherwise, if the list is not empty, “Drop more files to add them.” If the list is empty, “The .srt is written next to the file unless Settings says otherwise.”
- **No trailing footer control.** Export Debug Log remains in the Help menu (Help › Export Debug Log…) with the existing help text. It is not shown in this window.
- Batch-line counting, when the line clears, and the running “Converting N of M” form are unchanged from the 0.3.0 contract.

### 3.11 Drop targeting

The whole window remains the drop target (Open… is the alternative, per HIG). While targeted, keep the 3 pt accent rounded-rect overlay and switch the empty-well title to “Drop to convert.” Visual cues appear only while the drag is over the window.

### 3.12 Differences from the 2026-10-28 #8 HTML mockups

The #8 PNGs are approximate HTML renders, not screenshots. Fonts and glass will differ on a real Mac. In addition, this v2 target deliberately differs in these ways (items 1, 2, 3, 6 and 7 reflect Arezhik’s 30 Nov answers):

1. **Toolbar** is a plain row of standard macOS 13-safe items, **not** the #8 rounded capsule and **not** a macOS 26 Liquid Glass group. Decided 30 Nov.
2. **No large in-window “PGS2SRT” title.** The app name is in the title bar only. The #8 drawings showed both. Decided 30 Nov. Spacing under the toolbar is recast for a hint-only header (14 pt above, 12 pt below, 16 pt inset).
3. **Header hint** includes “.mkv files” (current, accurate copy). Decided 30 Nov.
4. **Footer** keeps the settings summary and the batch finish line (or the drop / empty hint). **Export Debug Log is not in the footer**; it is Help-menu only. Decided 30 Nov. The #8 drawings had no debug-log control in the footer either.
5. **Empty drop**, **intake banners**, **multi-track sub-rows**, **Review / awaiting-review**, and **problem badges** are designed into the look; they are absent from the #8 drawings and must not be dropped.
6. The blue “new in this change” outlines on the #8 HTML plan are **not** used. Clear Finished and the hover ✕ already shipped; #33 is a restyle.
7. **Default size is 720 × 560 pt** (today’s default is 720 × 520). Decided 30 Nov. With the in-window title gone, five typical rows plus the hint and footer fit comfortably.
8. Insets are a consistent 16 pt, tighter and more even than the current 20 / 12 mix.

---

## 4. Current-state: Settings

#33 does not restyle Settings. This section is the baseline, folding in the 11 Nov redesign, the #35 addendum, and what the brief reports as built after #60.

**Chrome (11 Nov, still in force).** Standard Settings window, toolbar panes, title follows the pane, last pane restored via `@AppStorage("settingsPane")`, minimize and zoom dimmed. Width 540–760 pt, opens at 620. All macOS 13. Grouped `Form`, label leading, control trailing, help under the label, mini switches.

**Height — document a gap, do not change it in #33.** The 11 Nov contract opens height at the pane content (General ≈ 490, Recognition ≈ 340, then ≈ 470 with #35 including the #34 row, Notifications ≈ 220 / ≈ 305 with the off note), minimum 300 (the form scrolls), maximum 640. The brief’s inventory reports a frame of 560 / 620 / 760 for height as well as width. I did not read the Settings source, so I cannot confirm the built numbers independently (A3). Restoring content-sized height is optional polish (§10), not part of #33.

**Panes.**

- **General.** Output — radio “Save .srt files” (Next to the source file / In a folder I choose), optional Folder row plus Choose…, menu “If the .srt already exists” (Overwrite it / Add a number / Skip that file), identifier `existingFilePicker`. After a file is converted — radio (Save the .srt right away / Hold it for review before saving) plus the existing help about the Review button. MKV files — mini switch “Choose subtitle tracks for each MKV”, identifier `chooseMKVTrackToggle`, help that PGS2SRT reads MKVs itself and MKVToolNix is a fallback.
- **Recognition › Text.** Menu “Subtitle language” (`languagePicker`); stepper “Pictures to read at once” 1…8 (`concurrencyStepper`); mini switch “Retry if no text is found” (`retryIfNoTextToggle`, default on, #35 copy and locked retry behavior); mini switch “Flag lines below 60% confidence” (`flagLowConfidenceToggle`, help: “Shown as ‘to check’ in Review.”). Experimental — mini switch “Detect italics” (`italicsToggle`), off, with the existing orange caution line. #35 is a layout addendum on top of the 11 Nov contract; its open questions (default on, label alternatives) remain Arezhik’s to confirm and are not reopened here.
- **Notifications.** Menu “Send a notification” (`batchNotificationPicker`): When a batch finishes / Only when something fails / Never. Help: only when PGS2SRT isn’t the active app; example summary “3 done, 1 failed, 1 skipped in 2m 14s”. If system notifications are off and the policy isn’t Never: yellow note plus Open System Settings. Locked when-to-notify behavior is unchanged.

---

## 5. Current-state: Review window

Not the #33 restyle target. Documented so later polish has a baseline. Behavior stays locked.

- Navigation title = file name; subtitle from cue count, edited count, unsaved state, optional track number. `searchable` in the toolbar, prompt “Search text”.
- Toolbar: previous/next cue chevrons (⌥⌘↑ / ⌥⌘↓), Next Problem, Merge (⌘K), Delete (⌘⌫), optional “File N of M to review” plus Next File when at least two finished reviews exist, Save (⌘S).
- Leading column (280–520, ideal 360): segmented Picker “Scope” (label hidden, accessibility label “Scope”) with All / Problems / Edited plus counts. **#36 is monitor-only:** keep this a segmented Picker (`.pickerStyle(.segmented)`). A SwiftUI-to-NSSegmentedControl bridge warning on mouse clicks is a known Apple bug; Arezhik’s decision (2026-11-30) is to note that Apple is aware of it and not to change the control now. I do not flag an alternative.
- Inset list of cues (number, text, optional word-by-word mark, timestamps, trailing problem flag, optional thumbnail). The 2026-11-10 cue-row decision stands: ⚠︎ flag at the trailing edge, 14 pt slot always reserved, 8 pt trailing inset, aligned to the text first baseline; the word-by-word bracket stays leading; selected failed rows use the selection text color; the #19 ? shares the trailing slot and failed wins.
- Problems scope shows a caption that fixed cues stay in the list until the person switches to All (**sticky membership — keep this**).
- Detail: single cue editor (times, duration, CueTextEditor, original picture well on a checkerboard, “Around this cue”); or a merge offer for a word-by-word group; or a multi-select panel; or “Select a cue”. “Nothing to review” / “This file is no longer in the queue.” empty states exist.
- Flags use icon plus words, never color alone. Failed = red triangle + “OCR failed” + Retry OCR, empty field with placeholder. Low confidence = orange ? + % + underlined uncertain words. Counts in the scope bar, the status bar and the queue row.
- Status bar: cue count; red OCR failed, orange low confidence, blue edited, word-by-word group counts; trailing “N selected” or “Problem N of M” / “Next problem ⌘'”.
- Close / switch-file unsaved prompt: Save / Don’t Save / Cancel. Save As uses an NSSavePanel titled “Save Subtitles”. Overwrite confirmation: “already exists” with Replace / Skip and optional “Apply to all”.
- Do not show PR #64 diagnostic UI.

---

## 6. Menus, shortcuts, alerts and notifications

#33 test requirement: every toolbar item remains in the menu bar.

**File menu**, in addition to the queue toolbar twins: Save, Save As… (⇧⌘S), Save All Reviewed, Review (⌘R), Review in New Window. Clear Finished uses ⌘⌫ only while a Review window is not key.

**Edit:** Undo / Redo; Merge Cues, Delete Cue, Find Next (⌘G) / Find Previous (⇧⌘G).

**View:** Show All Cues ⌘1, Show Problems ⌘2, Show Edited ⌘3, Show Pictures in List.

**Go:** Previous/Next Cue, Next/Previous Problem (⌘' / ⇧⌘"), Next File to Review.

**Help:** Export Debug Log…. This is now the only place the command appears in the UI (decided 30 Nov). It is not in the footer.

Other Review keys from the Phase 2 contract remain: ⌥⌘↑/↓ cue, Return commit+next, ⌥Return line break (verify on 13), ⌘K merge, ⌘⌫ delete, ⌘⏎ mark correct, ⌘F find, ⌘S / ⇧⌘S, ⌘R review.

**Alerts / notifications.** Could-not-save OK; unsaved-on-close Save / Don’t Save / Cancel; existing-file Replace / Skip; notification title “Batch finished” when the app is not active, per the locked Settings policy (once per batch, only when not frontmost).

---

## 7. Accessibility identifiers

Do not rename the identifiers tests rely on. #33 is visual only.

| Identifier | Where |
|---|---|
| `intakeBanner` | Queue intake banner |
| `emptyDrop` | Queue empty-drop well |
| `queueRow` | Parent queue row |
| `settingsSummary` | Footer settings summary |
| `batchLine` | Footer batch finish line |
| `existingFilePicker` | Settings › General, if the .srt already exists |
| `chooseMKVTrackToggle` | Settings › General, choose subtitle tracks |
| `languagePicker` | Settings › Recognition, subtitle language |
| `concurrencyStepper` | Settings › Recognition, pictures to read at once |
| `retryIfNoTextToggle` | Settings › Recognition, #35 retry switch |
| `flagLowConfidenceToggle` | Settings › Recognition, #34 confidence flag |
| `italicsToggle` | Settings › Recognition › Experimental, detect italics |
| `batchNotificationPicker` | Settings › Notifications |
| Review “Scope” | Accessibility label “Scope” on the segmented Picker |

`TrackSubrow` has no identifier today. Adding one is optional polish, not required for #33.

VoiceOver already has labels for Remove / Remove This Track, Review, Reveal, Cancel, and the Settings switches. Status color is accompanied by words. Full Keyboard Access for the mini switches and toolbar buttons stays as it is.

---

## 8. SwiftUI view mapping (macOS 13+)

Illustrative mapping for implementers; I did not read the current sources, so type names follow the brief’s inventory (A1).

| Piece | Suggested mapping |
|---|---|
| Queue window | `WindowGroup` → `ContentView`. Default size 720 × 560 (decided 30 Nov), minimum 560 × 420. |
| Title bar | Window title “PGS2SRT”. A unified toolbar style is fine on 13 if the items stay ordinary and ungrouped. No 26-only materials APIs. |
| Toolbar actions | `ToolbarItemGroup` (or separate `ToolbarItem`s) of the four existing text actions. No custom capsule. |
| Header | The 13 pt secondary hint only, 16 pt insets, 14 pt above and 12 pt below. No in-window title. |
| Banners | Existing `intakeBanner` view, restyled as in §3.3. |
| Empty drop | Existing `emptyDrop` view, restyled as in §3.4. |
| List | `ScrollView` + `LazyVStack` of `QueueRow` / `TrackSubrow`, 16 pt insets, hairline dividers. |
| Hover | Keep the AppKit `RowHover` tracking area. |
| Progress | `ProgressView(value:total:)` 4 pt linear + monospaced `n/total`; otherwise a small `ProgressView()` spinner plus the existing label. |
| Footer | `.safeAreaInset(edge: .bottom)` bottom bar: settings summary and batch line or hint only. No trailing Export Debug Log. |
| Review / Settings | Existing `ReviewRoot` / `SettingsView` scenes; no #33 restyle. Settings stays `TabView` with three panes. Review scope stays a segmented `Picker`. |

Use system semantic colors (`.secondary`, `.green`, `.red`, `.orange`, `.accentColor`, `.primary`) so Increase Contrast and Dark Mode keep working.

---

## 9. Decisions

### Locked from earlier contracts — do not reopen in #33

- Notification wording, when-to-notify, “Batch finished” title, once per batch only when not frontmost, and the Notifications pane choices.
- Sticky Problems membership in Review.
- #35 OCR-retry copy, placement, identifier `retryIfNoTextToggle`, and the locked retry behavior (one retry when the first Vision pass is empty and the picture has visible pixels; 2× upscale and ~10 px padding stay fixed and not user-facing; still-empty including word-by-word reveal keeps [OCR failed]; no neighbor-cue fallback).
- Track-picker rules from 0.3.0 (Tracks: N of M popover, no OK button, disabled once running, 0 checked = skipped, default-rule control left out).
- Cue-row trailing flag (2026-11-10).
- Review is a separate window (Option A). It never auto-opens. Save / Hold for review stays a Settings choice.
- #36: Review scope stays a segmented Picker; monitor only.
- Clear Finished and the hover ✕ never delete files on disk and do not ask for confirmation.
- Dock badge and determinate Dock progress, and the bounce-on-failure rule, from 0.3.0 Q4 — unchanged, not redrawn in these queue mockups.

### Decided in this contract

The following were recommended in v1 and **decided by Arezhik on 2026-11-30, per macOS Dev (test)**, except where noted as a continuing design rule from v1 that he did not change.

1. #33 is a visual restyle of the queue window only, reconciled with post-#8 features rather than dropping them.
2. **Plain standard toolbar items, no capsule, no Liquid Glass APIs.** (Decided 30 Nov.)
3. **App name in the title bar only; no large in-window “PGS2SRT” heading.** Hint-only header, with spacing recast. (Decided 30 Nov.)
4. **Header hint keeps the current MKV-inclusive copy.** (Decided 30 Nov.)
5. Even 16 pt insets; 13 / 11 / 13 typography for name, path and status; 8 pt row padding; 4 pt full-width determinate bar with monospaced n/total; no ETA. (The v1 26 pt in-window title is withdrawn.)
6. **Footer keeps the settings summary and the batch line (or the drop / empty hint). Export Debug Log is Help-menu only, not in the footer.** (Decided 30 Nov.)
7. **Default queue size 720 × 560 pt; minimum stays 560 × 420.** (Decided 30 Nov.)
8. Settings and Review are documented as current-state and are not restyled in the #33 PR.

---

## 10. Optional polish (not required to start the #33 PR)

1. **Settings height.** If the built window is really locked to 560–760 tall, restore the 11 Nov rule: height opens at the pane content, minimum 300 (form scrolls), maximum 640. This is a Settings layout fix, not queue work.
2. **Settings… in the queue toolbar.** The HIG says: include Settings in the App menu and avoid a Settings button in a window’s toolbar, because it takes space from frequent commands. Arezhik’s 30 Nov decision keeps a plain toolbar that still includes Settings…, matching today’s window. A later change could move it to the App menu only (⌘,). That would be a behavior/availability change and needs its own approval; it is not part of #33.
3. **TrackSubrow identifier.** Add an accessibility identifier so tests can target a sub-row directly. Do not rename `queueRow`.
4. **Review typography.** If a later polish pass tightens Review to match the new queue insets, do that as its own contract. Not #33.
5. **#35 open questions.** Default on, and the “Retry if no text is found” label, are still Arezhik’s to confirm on the 28 Nov addendum. Not #33.

---

## 11. Cited sources (exact quotes, verified with designkit cache-quote)

All of the following are in my HIG cache, under 90 days, no refresh for this contract. Retrieval timestamps below are converted from the cache’s UTC values to America/Denver.

**Toolbars** (https://developer.apple.com/design/human-interface-guidelines/toolbars), recorded 2026-10-30 (cache stamp 2026-10-30, 00:00 UTC, which is 29 October 2026, 5:00 PM America/Denver):

> A toolbar consists of one or more sets of controls arranged horizontally along the top or bottom edge of the view, grouped into logical sections.

> Group toolbar items logically by function and frequency of use.  For example, Keynote includes several sections that are based on functionality, including one for presentation-level commands, one for playback commands, and one for object insertion.

> Minimize the number of groups. Too many groups of controls can make a toolbar feel cluttered and confusing, even with the added space on iPad and Mac. In general, aim for a maximum of three.

> In a macOS app, the toolbar resides in the frame at the top of a window, either below or integrated with the title bar. Note that window titles can display inline with controls, and toolbar items don’t include a bezel.

**Settings** (https://developer.apple.com/tutorials/data/design/human-interface-guidelines/settings.json), fetched 11 November 2026, 6:18 PM America/Denver:

> Include a settings item in the App menu. Avoid adding settings buttons to a window’s toolbar, because doing so decreases the space available for essential commands that people use frequently. If you provide document-level options, add this item to your app’s File menu.

> Dim a settings window’s minimize and maximize buttons. It’s quick to open a custom settings window using the standard Command–Comma (,) keyboard command, so there’s no need to keep the window in the Dock, and because a settings window accommodates the size of the current pane, people don’t need to expand the window to see more.

**Progress indicators** (https://developer.apple.com/tutorials/data/design/human-interface-guidelines/progress-indicators.json), fetched 11 November 2026, 6:18 PM America/Denver:

> When possible, use a determinate progress indicator. An indeterminate progress indicator shows that a process is occurring, but it doesn’t help people estimate how long a task will take. A determinate progress indicator can help people decide whether to do something else while waiting for the task to complete, restart the task at a different time, or abandon the task.

> When possible, switch a progress bar from indeterminate to determinate. If an indeterminate process reaches a point where you can determine its duration, switch to a determinate progress bar. People generally prefer a determinate progress indicator, because it helps them gauge what’s happening and how long it will take.

> When it’s feasible, let people halt processing. If people can interrupt a process without causing negative side effects, include a Cancel button. If interrupting the process might cause negative side effects — such as losing the downloaded portion of a file — it can be useful to provide a Pause button in addition to a Cancel button.

**Accessibility** (https://developer.apple.com/design/human-interface-guidelines/accessibility), recorded 2026-10-30:

> Convey information with more than color alone. Some people have trouble differentiating between certain colors and shades. For example, people who are color blind may have particular difficulty with pairings such as red-green and blue-orange. Offer visual indicators, like distinct shapes or icons, in addition to color to help people perceive differences in function and changes in state. Consider allowing people to customize color schemes such as chart colors or game characters so they can personalize your interface in a way that’s comfortable for them.

**Drag and drop** (https://developer.apple.com/tutorials/data/design/human-interface-guidelines/drag-and-drop.json), fetched 26 November 2026, 8:20 PM America/Denver:

> Show people whether a destination can accept dragged content. For example, you might display an insertion point or highlight a containing view only when the destination can accept a dragged item, and show no visual feedback — or an explicit “not allowed” image, like the circle.slash from SF Symbols — when it can’t. Display highlighting or other visual cues only while the content is positioned above the destination, removing the visual feedback when people drag the content away. When there are multiple possible destinations, provide visual cues that help people identify one at a time.

**Windows** (https://developer.apple.com/tutorials/data/design/human-interface-guidelines/windows.json), fetched 11 November 2026, 10:30 PM America/Denver. The cached section heading is “visionOS windows”; the sentence is the general window-sizing guidance I am applying to the queue window’s minimum and proposed default:

> Choose a minimum and maximum size for each window to help keep your content looking great. People appreciate being able to resize windows as they customize their space, but you need to make sure your layout adjusts well across all sizes. If you don’t set a minimum and maximum size for a window, people could make it so small that UI elements overlap or so large that your app or game becomes unusable. For developer guidance, see Positioning and sizing windows.

Public issue sources (not HIG): media-forge #33 (open) and pgs2srt-uniMac #8 (closed), read as public issue pages on 30 November 2026. The two 2026-10-28 #8 mockup PNGs were fetched the same day from the public raw.githubusercontent.com URLs for those files on media-forge main.

---

## Assumptions

- **A1.** I did not read the repo or any app/PR code. Current-state layout, identifiers, sizes, copy and enablement come from the 2026-11-30 brief’s inventory (head 851e9d9, after #60) and from my earlier feature contracts. If the built app disagrees with the inventory, the app wins and I will revise.
- **A2.** Exact current typography (point sizes beyond “title2 semibold” for the header, and the precise current row padding mix) is taken from the inventory and from earlier drawings; I did not measure the running app.
- **A3.** Settings height 560 / 620 / 760 is quoted from the brief’s inventory, not independently verified. The 11 Nov contract still says content-sized 300–640.
- **A4.** `prominentReview` and `canReveal` follow the brief. I have not re-derived those conditions from code.
- **A5.** `TrackSubrow` has no accessibility identifier, as the inventory states.
- **A6.** Intake-banner message strings were not listed in the brief. The mockup line “2 files were already in the queue and were not added again.” is illustrative. Keep the shipped wording.
- **A7.** The empty-drop secondary sentence in the mockups (“Or choose Open… PGS2SRT reads PGS tracks from MKV files itself.”) polishes the inventory’s “secondary line about Open… and MKV PGS tracks.” Keep the shipped sentence if it already carries that meaning.
- **A8.** The #8 mockups I used are the public raw files of `2026-10-28_issue8-mockup-a.png` and `…-b.png` on media-forge main as of 30 November 2026. I did not open the local repo copy.
- **A9.** Notification body example “3 done, 1 failed, 1 skipped in 2m 14s” and the batch-line counting rules are taken from the 0.3.0 contract, not re-verified in code.
- **A10.** The Settings window identifier `pgs2srt.settings` and Review window id `"review"` are taken from the inventory.
- **A11.** I did not inspect PR #64; I only followed the instruction to keep its diagnostic UI out of this contract.
- **A12.** Arezhik’s five answers of 2026-11-30 reached me as relayed by macOS Dev (test). I did not read a GitHub comment or any app/PR code to confirm them.
