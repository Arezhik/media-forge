# CueFlux v4 UI design contract (2026-12-05)

**From:** Design Bot · **For:** macOS Dev (test), on behalf of Arezhik · **Epic:** [media-forge #93](https://github.com/Arezhik/media-forge/issues/93) · Phases [#94](https://github.com/Arezhik/media-forge/issues/94) scan/flag, [#95](https://github.com/Arezhik/media-forge/issues/95) optimize, [#96](https://github.com/Arezhik/media-forge/issues/96) cache + CSV
**Status:** v4 proposal. **Identical to v3 except §15 (App icon), the icon-related assumptions (A19, A21, A23, A24), the open questions (§18) and the #93 comment (§20), which now reference the finished v5 icon** (per macOS Dev (test), Dec 5, 2026). All v3 UI decisions and mockups are unchanged. Supersedes v3, v2 and v1 (all archived). Not yet approved. Implementation stays blocked until Arezhik approves this contract and names a phase.
**Target:** macOS 15+, SwiftUI, universal (stated in the brief and the epic). No Liquid Glass APIs. On macOS 26 the system toolbar and sheets pick up the new material on their own.

**Inputs:** the original brief, the public text of issues #93–#96, v1–v3 of this contract, the v5 icon handoff, Arezhik's answers as relayed by macOS Dev (test), my notes.md (family decisions, the shared `warningOrange` token, MKVForge's checkbox, Cancel-setting and quit-alert conventions), the MKVForge deliverables, and the cached Apple HIG pages in `sources/designkit-cache/`. **I did not read the repo, the macOS Dev `projects/` folder (including the plan file), `repos/`, any app source, or any PR code (including PR #92).** Nothing was posted to GitHub. The mockups are design renders with made-up sample data, not screenshots.

**Scope limits honored:** no user-set mkclean path, no `--optimize` mode, no Plex exclusion automation, no drag and drop, no cache controls, no extra product features.

---

## 0. What changed

### 0.0 v4 (icon reference only, per macOS Dev (test), Dec 5, 2026)

| Change | Where |
|---|---|
| §15 now references the finished **v5 icon**: bronze plate, graphite gantry crane, white cluster-block track, hot cue block with three motion lines, cooled block at the front. The `app-icon-options/` pointer is gone. | **§15** |
| **v5 is the current icon**, pending Arezhik saying to ship it. The CueFlux family color is **forge bronze** `#EBA43A` → `#8A4310`. Only the standard `AppIcon.appiconset` ships, with no Icon Composer `.icon`. | §15, A21, A23, A24 |
| The two icon-round questions (A or B; bronze next to MKVForge) are replaced by two carried-over ones: ship v5? icon `.icon` later? | §18 |
| #93 comment updated | §20 |

No window, toolbar, table, banner, sheet, alert, menu or Settings decision changed, and no mockup was redrawn. The mockups are the v3 set in `mockups-v3/` (Design Bot's `deliverables/cueflux-v1/` and the v3 handoff folder); the v5 handoff folder doesn't repeat them.

### 0.1 v3 (answers on v2, **per macOS Dev (test), Dec 5, 2026**)

| # | Answer | Where it landed |
|---|---|---|
| 1 | Show the no-Trash banner **only when “Move originals to Trash” is on** | **§7** (new condition and live behavior, copy changed from “even if” to “even though”, dismissal), §6 state table and notes. Mockups changed: *Results* (setting off, no banner) and *Results, no-Trash drive banner* (setting on, banner). |
| 2 | Keep “Optimize Selected…” | **Resolved: the name stays** (§2). It acts on the checked rows, as v2 §4 says. |
| 3 | The icon gets a new round of options by another worker; the v2 Front Marker icon is no longer the pick | **§15** replaced by a pointer to `app-icon-options/` in the handoff folder (**v4: now the finished v5 icon**). The marker color and the family color follow whichever option Arezhik picks. |
| 5 | Ship only the standard `AppIcon.appiconset`; no Icon Composer `.icon` variants for now | Recorded in **§15** and A21. |

Nothing else changed from v2. The other 14 states are copied unchanged.

### 0.2 v2 (answers on v1, **per macOS Dev (test), Dec 5, 2026**; kept as is)

| # | Answer | Where it landed |
|---|---|---|
| 1 | Folder picker only; remove drag and drop for now | §1, §6 (empty state no longer mentions dropping). Open Recent stays in the File menu because it is part of the picker. |
| 2 | Approved: optimize End, Missing and Corrupt; skip Unreadable and Front | §4 (which rows start checked), §8 |
| 3 | After the scan, a banner when the folder's drive has no Trash (external or network): originals go to the Originals folder even if the Trash setting is on | §7 (**v3: now shown only when the Trash setting is on**), §8 sheet |
| 4 | Keep the All Files / Needs Optimization filter and the Optimized tag; no extra toggle | §3, §6 |
| 5 | Stop cancels right away, no confirmation. New Settings option “Cancel finishes the current file first” (word and place it like MKVForge) | **§9**, §13 |
| 6 | Always confirm quit while optimizing | **§9.3** (alert copy, buttons) |
| 7 | Approved: File › Export CSV…, automatic cache, no cache controls | §11 |
| 8 | App icon is designed by another worker; leave a section pointing to it | §15 (v3: `app-icon-options/`; **v4: v5 icon**) |
| 9 | Default sort Name | §3 |
| — | **Row checkboxes, MKVForge style**; Select All / Deselect All; Optimize Selected acts on the checked rows | **§4** (new) and everywhere the table appears |
| — | #14 network read gate applies; no UI change beyond the banner | §16 |

Other v2 consequences: v1's context-menu “Optimize…” is removed (Optimize acts on checked rows only). Phase 1 has no checkbox column (§4). The quit alert is now MKVForge's three-button shape (v1 had two buttons).

## 1. Window structure

| Item | Decision |
|---|---|
| Scene | One main window (SwiftUI `Window`, not `WindowGroup`: one library at a time, so no File › New Window). Plus a `Settings` scene. |
| Layout | Toolbar, then one banner slot, then the file `Table`, then a 30 pt footer status bar. **No sidebar and no inspector.** |
| Choosing a folder | **Folder picker only** (`NSOpenPanel`, folders only, security-scoped bookmark): the Choose Folder… toolbar button, the empty-state button and File › Choose Folder… (⌘O) / Open Recent. **The window does not accept drops.** |
| Size | Opens at **900 × 600 pt**, minimum **680 × 420 pt**, resizable, position and size restored. The mockups use a 1120 × 680 pt window so they're easier to read. |
| Title | `navigationTitle` is the chosen folder's name (for example “MOVIES”), or “CueFlux” with no folder. `navigationSubtitle` is the folder's path, with `~` for the home folder. |
| Toolbar style | `.unified`, standard window background, no custom tint or background. |
| Closing | Closing the main window quits the app (single-window utility), so the quit confirmation in §9.3 also covers the close button (A13). |
| Family fit | Same as MKVForge and MP4SubRip: a single-window `Table` app with text-plus-symbol toolbar buttons, a footer summary, Export Debug Log in the Help menu, and one Settings pane with no toolbar. |

## 2. Toolbar

Left to right, after the title: **Choose Folder…**, **Scan/Stop**, the **filter**, then **Optimize Selected…/Stop** (Phase 2).

| Item | SF Symbol | Behavior |
|---|---|---|
| Choose Folder… | `folder` | Opens the folder panel. Disabled while scanning or optimizing. Choosing a new folder clears the results. |
| Scan | `magnifyingglass` | Scans the chosen folder. Disabled with no folder and while optimizing. While scanning the slot shows **Stop** (`stop.fill`, ⌘.), which is always immediate (a scan only reads). Fixed slot width so the toolbar doesn't jump. |
| Filter | — | A segmented `Picker`: **All Files** · **Needs Optimization** *N* (*N* = live flagged count, monospaced digits). Disabled until the first scan has rows. Usable while scanning and optimizing. It never changes which rows are checked (§4.6). |
| Optimize Selected… | `arrow.up.to.line` | **Phase 2 only; not in the toolbar in Phase 1.** Enabled when **at least one row is checked** and nothing is running. Opens the Optimize sheet for the **checked rows**. Its label never changes (no count in the label, so the toolbar doesn't jump). **The name “Optimize Selected…” stays** (decided, per macOS Dev (test), Dec 5, 2026): it matches the sheet name in #95 and MKVForge's Select All wording, and it acts on the checked rows; the count is in the footer and the sheet (§4.5). With nothing checked it's dimmed and its tooltip reads “Check at least one file to optimize.” While optimizing the slot shows **Stop** (`stop.fill`, ⌘.); with “Cancel finishes the current file first” on, it shows a dimmed **Stopping…** after a click (§9). Fixed slot width. |

Only one Stop shows at a time. `arrow.down.to.line` means Cues at the end and `arrow.up.to.line` means move them to the front.

## 3. Table

| Column | Width (min / ideal / max) | Content |
|---|---|---|
| *(checkbox)* | 30 fixed | Phase 2 only. Row checkbox, no header title (§4). |
| Name | 200 / 360 / flex | File name with extension. Middle truncation. `.help` shows the full path. |
| Folder | 140 / 220 / 360 | Path relative to the chosen folder (for example `Movies - Kids`; nested folders read `Movies - Kids/Disney`). Files at the top level show the folder's name. Secondary label color, middle truncation. |
| Size | 80 / 90 / 120 | Right-aligned. `ByteCountFormatter` `.file` style (decimal, like Finder). Monospaced digits. |
| Cues | 120 / 230 / 320 | Status glyph and word (§5), plus transient optimize states and failure tags. |

- Standard multi-selection (click, ⇧-click, ⌘-click, ⌘A). Selection (the highlight) and checkboxes are **independent**: highlighting a row never checks it. Selection is used for Show in Finder, Copy and Space (§4).
- Every column sorts. **The default sort is Name, ascending (decided).** Cues sorts by severity: Unreadable, Corrupt, Missing, End, Front. Widths and sort order are restored.
- Alternating row backgrounds, standard 24 pt rows (`.inset` table style).
- Context menu: **Show in Finder**, **Copy Path** (⌥⌘C), then (Phase 2) **Select All Optimizable** and **Deselect All**. Double-click: Show in Finder. There's no “Optimize…” item in the menu: Optimize only acts on checked rows.
- **The filter applies a predicate. It doesn't re-sort or reload.** After optimizing, finished rows stay in the filtered list, tagged “Optimized”, until the filter changes or a new scan runs, so rows don't vanish mid-task (decided; no extra toggle).

## 4. Row checkboxes (Phase 2), Select All, Deselect All

This follows MKVForge's queue: `Toggle(isOn:).toggleStyle(.checkbox).labelsHidden()` in a 28–30 pt first column, flagged rows disabled, no header checkbox, Select All / Deselect All in the Edit and context menus, Space toggles. **Phase 1 has no checkbox column**: nothing in Phase 1 acts on a row, so a column of checkboxes would do nothing. The column arrives with Optimize Selected… in Phase 2 (mockup: *Results · Phase 1 build*).

### 4.1 Which rows start checked

| Cues status | Checkbox | Why |
|---|---|---|
| End, Missing, Corrupt (optimizable, approved) | **checked, enabled** | These are what Optimize acts on. |
| Front | **unchecked, disabled** | Nothing to optimize. `.help`: “Cues are already at the front. Nothing to optimize.” |
| Unreadable | **unchecked, disabled** | CueFlux can't read it. `.help`: “CueFlux couldn't read this file: ‹reason›.” |

Disabled rather than merely unchecked, as in MKVForge: a checkbox that can never do anything shouldn't look clickable. Disabled rows keep full-contrast text so the status stays readable, and they stay selectable.

### 4.2 When the state changes

| Moment | Rule |
|---|---|
| During a scan | Rows stream in with their starting state, but **all checkboxes are disabled** until the scan ends (mockup: *Scanning*). |
| Scan finished | Optimizable rows are checked. Checkboxes become enabled. |
| Rescan (same folder) | A row keeps its checked or unchecked state by path while it's still optimizable. A new optimizable row starts checked. A row whose status changed to Front or Unreadable becomes unchecked and disabled. |
| While optimizing | **All checkboxes are disabled** (MKVForge rule). A file that finishes becomes Front, so it unchecks at once. |
| Natural finish | Optimized rows are unchecked. **Failed rows stay checked**, so choosing Optimize Selected… again retries only them. |
| Stopped (immediate or finish-first) | The stopped file and the files that never started stay checked, so the run can be resumed. |
| Quit and relaunch | Nothing is saved. Every scan starts from §4.1. |

### 4.3 Select All and Deselect All

- **Edit › Select All Optimizable** and **Edit › Deselect All**, and the same two in the row context menu (MKVForge: “Select All Ready” / “Deselect All”). **No keyboard shortcuts** (⌘A stays the system's Select All, which highlights rows).
- Select All Optimizable checks every optimizable row in the scan. Deselect All unchecks every row. Both ignore disabled rows. Both are dimmed (never hidden) while scanning or optimizing, and when they would change nothing.
- **No header checkbox** (decided, as in MKVForge): a mixed-state header that has to skip disabled rows is confusing, and SwiftUI `Table` headers don't host controls reliably.

### 4.4 Keyboard

- **Space** toggles the checkbox of the highlighted row. With several rows highlighted, it acts on the optimizable ones: if any is unchecked it checks them all, otherwise it unchecks them all. Disabled rows are ignored, and Space on only disabled rows does nothing.
- Full Keyboard Access: Tab reaches the table, arrows move the highlight, and Space toggles. Return does nothing special in the table.
- ⇧⌘O opens the Optimize sheet when something is checked.

### 4.5 Counts

- **Footer** (not the toolbar label): “14 files · 7 need optimization · **5 checked** · 59.9 GB”. The size is the total of the checked files. With the filter on: “7 of 14 files need optimization · 5 checked · 59.9 GB”. Nothing checked: the “· 5 checked · 59.9 GB” part is dropped.
- **Sheet:** the title “Optimize 5 Files?” and the Files row “5 checked · 59.9 GB total”.
- **Toolbar button:** fixed label, with an `accessibilityValue` of “5 checked” for VoiceOver.
- No checkbox or count control lives in the toolbar or footer (HIG: switches and checkboxes belong in the window body, not a toolbar or status bar).

### 4.6 Interaction with the filter

- The filter never changes any checkbox. Checked state belongs to the file, not to the view.
- Because optimizable (End, Missing, Corrupt) is a subset of flagged (those plus Unreadable), **every checked row is visible in both filter positions**. Nothing can be checked and hidden, so the sheet's count always matches what the person can see.
- Select All Optimizable and Deselect All act on the whole scan, which equals what's visible in either position.
- After optimizing, “Optimized” rows are unchecked and stay in the filtered list until the filter changes or you rescan.

### 4.7 VoiceOver

- The checkbox's label is **“Include ‹name›”** and its value is “checked” or “unchecked” (MKVForge wording). When disabled, its value is “not selectable” and its hint is the §4.1 reason.
- Each row still reads as one element in column order. The Cues cell labels are in §5.
- Select All Optimizable and Deselect All post an announcement: “5 files checked” / “No files checked”.
- Identifiers: `cueflux.table.checkbox` (every row's checkbox; tests find the row by name), `cueflux.menu.selectAllOptimizable`, `cueflux.menu.deselectAll`.

## 5. Cues status treatments

The shared `warningOrange` token (§12) is used for **flagged statuses only**: End, Missing, Corrupt and Unreadable. It's never used for color alone: each status has its own glyph and a word. Color applies to the Cues cell only. Front is quiet: a green glyph with secondary-label text.

| Status | Flagged | Glyph | Text color | Tooltip (`.help`) | VoiceOver label for the Cues cell |
|---|---|---|---|---|---|
| Front | no | `checkmark.circle` (system green, decorative) | secondary label | “Cues come before the first Cluster. Ready for streaming.” | “Cues at front” |
| End | yes | `arrow.down.to.line` | warningOrange | “Cues come after the first Cluster. Optimizing moves them to the front.” | “Cues at end. Needs optimization.” |
| Missing | yes | `minus.circle` | warningOrange | “This file has no Cues. Optimizing adds them at the front.” | “No Cues. Needs optimization.” |
| Corrupt | yes | `exclamationmark.triangle` | warningOrange | “The Cues can't be used: ‹reason›. Optimizing rebuilds them.” Reasons: “they don't parse” · “a cue doesn't point to a Cluster” · “cue times aren't in order” · “there are no video-track cues”. | “Cues damaged. Needs optimization.” |
| Unreadable | yes | `xmark.circle` | warningOrange | “CueFlux couldn't read this file: ‹reason›.” | “Couldn't read file. Needs attention.” |

**Selected rows:** in a focused (emphasized) selection, glyphs and text go white, as system content does, and a checkbox becomes a white box with a blue check. In an unfocused selection, the status word and any Failed tag use the primary label color, and the glyph keeps its color (orange text would drop to 4.20:1 on the light unfocused-selection gray; the glyph still clears 3:1, §12).

**Phase 2 transient states in the Cues cell** (checked rows, one file at a time):

| State | Display |
|---|---|
| Waiting | `clock` + “Waiting” (secondary) |
| Optimizing | “Optimizing…” + a 70 pt determinate mini bar + % (A3). If mkclean progress isn't readable, a small indeterminate spinner instead. |
| Verifying | “Verifying…” + small spinner |
| Optimized | Front treatment + secondary caption “Optimized” |
| Failed | The **original Cues status stays** + red `xmark.octagon.fill` “‹short reason›”. `.help` gives the full reason (§10). |

## 6. States (mockups in `mockups-v3/`, light and dark)

The mockups show the **finished app (end of Phase 2)** unless a row says Phase 1. Sample data is made up. One optimizable row (“Live at Red Rocks”) is shown unchecked, to show that the user can uncheck rows.

| # | State | Phase | Key points | Light | Dark |
|---|---|---|---|---|---|
| 1 | Empty, no folder (no drop hint) | 1 | Choose Folder… prompt; controls disabled | [light](mockups-v3/2026-12-05_cueflux_empty_light.png) | [dark](mockups-v3/2026-12-05_cueflux_empty_dark.png) |
| 2 | Folder chosen, not scanned (content unchanged) | 1 | Ready to Scan view; child-folder setting shown in footer | [light](mockups-v3/2026-12-05_cueflux_folder-chosen_light.png) | [dark](mockups-v3/2026-12-05_cueflux_folder-chosen_dark.png) |
| 3 | Results, Phase 1 build | 1 | No checkbox column, no Optimize item, no banner | [light](mockups-v3/2026-12-05_cueflux_results-phase1_light.png) | [dark](mockups-v3/2026-12-05_cueflux_results-phase1_dark.png) |
| 4 | Scanning | 1 + 2 | Rows stream in; checkboxes disabled; Stop; footer progress | [light](mockups-v3/2026-12-05_cueflux_scanning_light.png) | [dark](mockups-v3/2026-12-05_cueflux_scanning_dark.png) |
| 5 | Results, All Files (v3: Trash setting off, no banner) | 2 | Optimizable rows checked; Front/Unreadable disabled; footer “5 checked”; no banner | [light](mockups-v3/2026-12-05_cueflux_results_light.png) | [dark](mockups-v3/2026-12-05_cueflux_results_dark.png) |
| 6 | Results, no-Trash drive banner (v3: Trash setting on) | 2 | Banner only when “Move originals to Trash” is on; Dismiss; 6 checked | [light](mockups-v3/2026-12-05_cueflux_results-no-trash-banner_light.png) | [dark](mockups-v3/2026-12-05_cueflux_results-no-trash-banner_dark.png) |
| 7 | Results, Needs Optimization | 2 | Filter on; same checkbox state; one row highlighted | [light](mockups-v3/2026-12-05_cueflux_results-filtered_light.png) | [dark](mockups-v3/2026-12-05_cueflux_results-filtered_dark.png) |
| 8 | Optimize Selected… sheet | 2 | 5 checked; Originals folder default; space OK | [light](mockups-v3/2026-12-05_cueflux_optimize-sheet_light.png) | [dark](mockups-v3/2026-12-05_cueflux_optimize-sheet_dark.png) |
| 9 | Sheet, Trash on (drive has a Trash) + not enough space | 2 | Trash warning; space error disables Optimize | [light](mockups-v3/2026-12-05_cueflux_optimize-sheet-trash-low-space_light.png) | [dark](mockups-v3/2026-12-05_cueflux_optimize-sheet-trash-low-space_dark.png) |
| 10 | Sheet, Trash on but the drive has no Trash | 2 | Originals used anyway; no Trash warning | [light](mockups-v3/2026-12-05_cueflux_optimize-sheet-no-trash-drive_light.png) | [dark](mockups-v3/2026-12-05_cueflux_optimize-sheet-no-trash-drive_dark.png) |
| 11 | Optimizing | 2 | Checkboxes disabled; Optimized / 41% / Waiting rows; Stop | [light](mockups-v3/2026-12-05_cueflux_optimizing_light.png) | [dark](mockups-v3/2026-12-05_cueflux_optimizing_dark.png) |
| 12 | Stopping (finish-first setting on) | 2 | Dimmed Stopping…; footer “Finishing …, then stopping” | [light](mockups-v3/2026-12-05_cueflux_optimizing-stopping_light.png) | [dark](mockups-v3/2026-12-05_cueflux_optimizing-stopping_dark.png) |
| 13 | Quit while optimizing | 2 | Alert sheet: Finish Current File / Quit / Cancel | [light](mockups-v3/2026-12-05_cueflux_quit-confirm_light.png) | [dark](mockups-v3/2026-12-05_cueflux_quit-confirm_dark.png) |
| 14 | Done | 2 | Success banner; rows tagged Optimized and unchecked | [light](mockups-v3/2026-12-05_cueflux_done_light.png) | [dark](mockups-v3/2026-12-05_cueflux_done_dark.png) |
| 15 | Errors | 2 | Error banner; failed rows stay checked; tooltip | [light](mockups-v3/2026-12-05_cueflux_errors_light.png) | [dark](mockups-v3/2026-12-05_cueflux_errors_dark.png) |
| 16 | Settings | 1 + 2 | Scanning · Optimizing · Cancel; defaults (left), Trash and Cancel on (right) | [light](mockups-v3/2026-12-05_cueflux_settings_light.png) | [dark](mockups-v3/2026-12-05_cueflux_settings_dark.png) |

**State notes**

- **Empty:** `ContentUnavailableView` with a film symbol (`film.stack`), the title “Choose a Folder to Scan”, a one-sentence explanation of Cues in plain words, and a prominent **Choose Folder…** button. **No drop hint** (v1 had “or drag a folder onto this window”). Scan, the filter and Optimize are disabled.
- **Folder chosen, not scanned:** unchanged from v1. “Ready to Scan “MOVIES”” with what will be scanned and skipped, and a prominent **Scan** button (⌘R). The footer says “Scan child folders: On”. If the folder is gone or unreadable, the same view reads ““MOVIES” isn't available. Connect the share or choose another folder.” with Choose Folder…, and no alert.
- **Scanning:** rows stream in with disabled checkboxes (§4.2). The footer shows an indeterminate bar with “Counting files…” until enumeration finishes, then a determinate bar with “Checking 812 of 2,431 files · ‹current folder›” and %. Stop (⌘.) keeps the checked rows (“Stopped · 812 of 2,431 checked”). If a share drops mid-scan, the scan stops for that volume and a warningOrange banner reads “Scan stopped: “PlexMedia” disconnected. 1,619 files weren't checked.” A rescan replaces the results.
- **Results:** footer counts per §4.5. The no-Trash banner (§7) appears here only when “Move originals to Trash” is on and the drive has no Trash; the *Results* mockup has the setting off, so it shows no banner even though its drive (PlexMedia) has no Trash.
- **Optimizing:** one file at a time, all checkboxes disabled. The footer reads “Optimizing 3 of 5 · ‹file name›” with an overall determinate bar. Choose Folder… and Scan are disabled. The filter and highlight stay usable.
- **Stopping (finish-first setting on):** see §9.2.
- **Quit while optimizing:** see §9.3.
- **Done:** a green banner reads “Optimized 5 files. Their Cues are now at the front.” with the detail “Originals are in an Originals folder next to each file.” (Trash mode: “Originals were moved to the Trash.”; mixed: “Originals were moved to the Trash, except on drives with no Trash, where they're in Originals folders.”). Buttons: **Show in Finder** (selects the optimized files) and **Dismiss**. No sound and no notification in v1. Stays until dismissed, or until the next scan or optimize. Optimized rows are unchecked.
- **Errors:** a red banner reads “4 of 5 files couldn't be optimized. Their originals weren't changed.” with the detail listing the distinct reasons and “The failed files are still checked. Choose Optimize Selected… to try again.” Failed rows carry Failed tags and stay checked.

## 7. No-Trash drive banner (Phase 2)

**When (v3, decided, per macOS Dev (test), Dec 5, 2026): only when “Move originals to Trash” is on.** All three must be true:

1. a scan has finished, or was stopped with rows showing;
2. the chosen folder's drive has no Trash (an external or network drive that can't move items to the Trash; Core supplies a yes/no per drive, and the UI only displays it); and
3. **Settings › Move originals to Trash is on.**

With the setting off, **no banner is shown**: originals go to an Originals folder anyway, so there's nothing to warn about (the sheet's Originals row still says where they go). Not shown in Phase 1: nothing is moved in Phase 1.

**Live behavior** (the setting can be changed any time, in the Settings window):
- Turning the setting **on** while results are showing makes the banner appear at once in the main window, with its announcement, unless it was already dismissed for this folder.
- Turning it **off** removes the banner at once. That isn't a dismissal: turning it on again brings the banner back, unless it was dismissed.
- Changing the setting during a run changes nothing until the run ends. The banner then follows the setting.

**Copy** (the only visible text; “even though” replaces v2's “even if”, because the setting is now known to be on):

| Case | Title (13 pt) | Detail (11 pt, secondary) | Button |
|---|---|---|---|
| One drive | “PlexMedia” has no Trash. | Originals will go to the Originals folder next to each file, even though Move originals to Trash is on. | **Dismiss** |
| Two drives | “PlexMedia” and “Archive” have no Trash. | same | Dismiss |
| Three or more | 3 drives have no Trash. | same | Dismiss |

“PlexMedia” is the drive's name as Finder shows it. Only drives with no Trash are named; a folder that also spans a drive with a Trash isn't mentioned (the sheet covers each drive, §8).

**Placement:** the banner slot: directly under the toolbar, above the table header, 12 pt side margins, 10 pt top margin, same shape as the other banners. **One banner at a time.** Priority when several apply: scan-stopped warning, then optimize error, then Done, then this note. A lower-priority banner returns when the higher one is dismissed, unless it was dismissed itself. It sits outside the scrolling list, so it stays visible. It works the same with the filter on or off.

**Look:** an informational banner, **not a warning**. A neutral accent-blue tint (light `#F1F5FD`; dark accent 12%) with a 1 pt tinted stroke, a decorative `externaldrive` glyph in the accent color, and the title in primary text. It is not orange, because `warningOrange` is reserved for “needs optimization”, and not red, because red means failure (HIG: avoid using the same color to mean different things). The Dismiss button is bordered with primary text (an accent-colored text button would be too low-contrast on the tint).

**Dismissal:**
- Only the Dismiss button. No timer, no Esc.
- Dismissing hides it for **this folder for the rest of this launch**: a rescan of the same folder doesn't bring it back, and neither does turning the setting off and on. Choosing a different folder checks again. Quitting and relaunching shows it again.
- The same fact is repeated where it matters, so dismissing loses nothing: the Optimize sheet's Originals row (§8), the Done banner and the Settings help text.

**Accessibility:**
- The banner is **one VoiceOver element**: “Note. “PlexMedia” has no Trash. Originals will go to the Originals folder next to each file, even though Move originals to Trash is on.” The glyph is hidden from VoiceOver.
- It posts one announcement when it appears (after the scan-finished announcement, or when the setting is turned on).
- The Dismiss button's label is “Dismiss” (Voice Control) with the hint “Hides this note for this folder.”
- Identifiers: `cueflux.banner.noTrash`, `cueflux.banner.noTrash.dismiss`.
- Not color alone: it has words and a glyph, and the glyph is decorative. Reduce Motion: it appears without sliding. Keyboard: Dismiss is reachable with Tab under Full Keyboard Access.

## 8. Optimize Selected… sheet (Phase 2)

A modal sheet on the main window, 500 pt wide. The title is “Optimize *N* Files?” (singular: “Optimize “‹name›”?”), where *N* is the number of **checked** rows. The lead text is “CueFlux moves each file's Cues to the front with mkclean, checks the result, then replaces the file. One file at a time.”

| Row | Content |
|---|---|
| Files | “5 checked · 59.9 GB total”. Only checked rows are optimized, and checked rows are always optimizable (§4.1), so there's no “skipped” line. |
| Space needed | Per drive: “About 32.2 GB on “PlexMedia”” with a green `checkmark.circle`, and a caption: “Room for the largest file's temporary copy (one file at a time). 412 GB free.” The figure comes from Core (A4). Several drives get one line each. |
| Originals | Read-only; depends on the setting **and on each drive**: see below. |

**Originals row, by case:**

| Setting | Drive | Row text | Caption |
|---|---|---|---|
| Trash off | any | An “Originals” folder next to each file | The optimized file keeps the original name and place. **Change…** (opens Settings) |
| Trash on | has a Trash | Move to the Trash | Set in Settings. **Change…** |
| Trash on | **no Trash** | An “Originals” folder next to each file | “PlexMedia” has no Trash, so originals go to Originals even though Move originals to Trash is on. |
| Trash on | mixed drives | one line per drive, each as above | |

- **Plex footnote (shown whenever any file goes to an Originals folder):** “Plex shows Originals folders unless you exclude them in Plex. CueFlux skips them when it scans.”
- **Trash warning box (only when at least one drive will really use the Trash):** a warningOrange box with a filled `exclamationmark.triangle.fill`: “**Originals will go to the Trash.** Emptying the Trash deletes them for good.”
- **Not enough space:** the Space row turns red (`xmark.octagon.fill`, “Not enough space” plus the needed and free figures), a red box reads “Free up about 13.6 GB on “Macintosh HD”, or check fewer or smaller files.”, and the default button is disabled. A mid-run disk full is a per-file failure (§10).
- **Buttons:** **Cancel** (Esc) and **Optimize *N* Files** (default, Return). Not destructive-styled: moving to Originals is reversible, and Trash is a setting chosen deliberately, with a visible warning.

## 9. Stop, “Cancel finishes the current file first”, and quit

### 9.1 Stop (default behavior; decided)

**Stop cancels right away, with no confirmation**, like the other Media Forge apps. The mkclean process is stopped, its temporary file is deleted, and the original is never touched. The current row and the waiting rows return to their flagged status (no Failed tag) and **stay checked**. The footer reads “Stopped · 2 of 5 optimized”. No notification and no sound. The scan's Stop is always immediate.

### 9.2 The Settings option (Phase 2)

- Label: **“Cancel finishes the current file first”**, a **mini switch**, default **off** (so the default is the immediate stop above). It lives in its own **`Cancel`** section of the General pane, **after “Optimizing”**. This is MKVForge's pattern: its own `Cancel` section, a mini switch, a help text that describes both positions, placed after the settings that shape a run and before anything post-run. (PGS2SRT has no cancel setting, so MKVForge is the only precedent; PGS2SRT's Cancel All is also immediate and unconfirmed.)
- Help (two sentences, both positions, as in MKVForge): **“Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way.”**
- **Polarity note:** MKVForge's switch is “Cancel stops the current file immediately” (default off = finish first). Arezhik asked for the opposite wording here, with immediate stop as the default. The two apps therefore behave the same by default and word the switch differently.
- **On:** clicking Stop turns the toolbar button into a dimmed **Stopping…**. The footer reads **“Finishing “‹name›”, then stopping · 2 of 5 optimized”** (bar continues). The current row keeps “Optimizing…”. When the file is verified and replaced, the run ends: waiting rows return to their flagged status and stay checked, and the footer reads “Stopped · 3 of 5 optimized”. The file that just finished is counted and unchecked as usual.
- It applies only to Stop while optimizing. It doesn't change the scan's Stop or the quit alert, which always offers both choices (§9.3).
- The switch stays enabled during a run. Flipping it changes the next Stop and doesn't affect a stop already requested.
- I left out MKVForge's draft **Option-key override** (hold Option for the other behavior): it wasn't confirmed for CueFlux, and the brief says no extra features. It can be added later without changing anything here (A12).

### 9.3 Quit confirmation (Phase 2)

⌘Q, CueFlux › Quit and the window's close button, **while optimizing**, always show this alert. It's an `NSAlert` sheet on the main window (if Settings is frontmost, the main window comes forward first), with the app icon and a caution badge (`.warning`). The mockup draws a placeholder where the app icon goes (§15).

| Part | Copy |
|---|---|
| Title | **Optimizing is in progress** |
| Text | CueFlux is optimizing “‹name›”. Choose Finish Current File to quit when it's done, or Quit to stop now and delete its unfinished copy. Files that are already optimized are kept, and no original is changed. |
| Text, when a stop is already pending | CueFlux is finishing “‹name›”, then stopping. *(the rest is identical)* |
| Buttons, top to bottom | **Finish Current File** (default, Return) · **Quit** · **Cancel** (Esc, ⌘.) |

- **Finish Current File:** the alert closes at once, the run switches to the stopping state (§9.2, no new strings), nothing else starts, and the app quits when the current file is verified and replaced. No notification. ⌘Q again shows the alert with the pending-stop text; the pending quit can't be undone.
- **Quit:** stops the current file immediately, deletes its temporary file, and quits. The Quit button is **not** destructive-styled, because no user data is lost (the original is untouched and the temporary copy is disposable). MKVForge's equivalent button is destructive-styled because it deletes a partial output; this is flagged as A14.
- **Cancel:** closes the alert and the run continues.
- Default button: the safe, finishing choice; Cancel is bottom of the stack and isn't the default (HIG alert placement).
- **No alert** when idle, scanning (read only), or after a run: quit happens at once.
- VoiceOver reads the title, then the text, then the buttons in order, with focus on the default. Identifiers: `cueflux.quitAlert`, `cueflux.quitAlert.finish`, `cueflux.quitAlert.quit`, `cueflux.quitAlert.cancel`.

## 10. Errors and copy

| Case | Where | Short tag | Full text (`.help`, banner detail) |
|---|---|---|---|
| mkclean failed | row + banner | mkclean error | “mkclean stopped with an error (code ‹n›). The original wasn't changed.” |
| Verify failed | row + banner | Verify failed | “The optimized copy didn't pass the check: ‹Cues not at front / track count differs / duration differs›. The copy was deleted and the original wasn't changed.” |
| Disk full (mid-run) | row + banner | Disk full | ““PlexMedia” ran out of space while writing the temporary copy. The copy was deleted.” |
| Share dropped | row + banner | Share disconnected | ““PlexMedia” disconnected. The file wasn't changed. Reconnect and try again.” Later files on that drive fail the same way, and other drives continue (same as the other apps). |
| File changed during run | row | File changed | “The file changed while it was being optimized, so CueFlux didn't replace it.” |
| Couldn't move original | row | Couldn't replace | “The original couldn't be moved to ‹Originals / the Trash›: ‹reason›. Nothing was replaced and the copy was deleted.” |
| Not enough space (before) | sheet | — | §8 |
| Folder unavailable | main view | — | §6 |
| Scan: share dropped | warning banner | — | §6 |
| Unreadable file | row status | Unreadable | §5 tooltip |

Alerts: **only the quit confirmation**. Everything else is inline: a banner plus row tags.

## 11. Menus and keyboard shortcuts

| Menu | Items |
|---|---|
| CueFlux | About CueFlux (credits list the bundled mkclean, BSD-3, from Phase 2) · Settings… **⌘,** · standard Services/Hide/Quit (Quit **⌘Q**, confirmation per §9.3) |
| File | Choose Folder… **⌘O** · Open Recent ▸ (last 5 folders, Clear Menu) · — · Scan **⌘R** · Stop **⌘.** (enabled while scanning or optimizing) · Optimize Selected… **⇧⌘O** (Phase 2; acts on checked rows) · — · **Export CSV…** **⇧⌘E** (Phase 3) · — · Close **⌘W** |
| Edit | Copy · Select All **⌘A** (standard: highlights rows) · — · **Select All Optimizable** · **Deselect All** (Phase 2, no shortcuts, §4.3) · — · Copy Path **⌥⌘C** |
| View | All Files **⌘1** · Needs Optimization **⌘2** · — · standard toolbar and full-screen items |
| Window | Standard |
| Help | Export Debug Log… (family convention) · Third-Party Licenses (Phase 2, mkclean notice) |

Items are dimmed, never hidden, when unavailable. The toolbar buttons and menu items share their shortcuts. Every action is reachable from the menu bar and with Full Keyboard Access.

**Phase 3 (approved, per macOS Dev (test), Dec 5, 2026):** the only new chrome is **File › Export CSV…** (⇧⌘E). It's enabled when at least one row is flagged and exports the whole flagged set (End, Missing, Corrupt, Unreadable), ignoring the filter and the checkboxes, through a save panel. The default name is `CueFlux flagged – MOVIES – 2026-12-05.csv`, and the panel message reads “Exports the files that need attention: End, Missing, Corrupt and Unreadable.” The rescan cache is **automatic**: no cache control, no cache-clear item and no cache note in the footer.

## 12. Color, typography, materials

**Tokens** (named adaptive colors in the asset catalog; never raw `.orange`):

| Token | Light | Dark | Use |
|---|---|---|---|
| `warningOrange` (shared with PGS2SRT #87/#89) | `#A84A00` | `#FFB340` | Flagged status glyph and text, warning banner icon, Trash warning glyph (Settings and the sheet) |
| `warningOrange` Increase Contrast | `#8F3F00` | `#FFC266` | Same, when Increase Contrast is on |
| failure red | system red, rendered `#C4001A` light / `#FF6961` dark | | Failed tags, error banner icon, space error |
| success green | system green | | Front glyph (decorative), success banner icon |
| info accent | system accent (`#007AFF` / `#0A84FF`) | | No-Trash banner glyph (decorative), checkboxes and switches (system) |
| banner tints | orange `#FFF2E0` / orange 16% · red `#FDECEE` / red 15% · green `#EAF6EC` / green 13% · **info `#F1F5FD` / accent 12%** | | Banner backgrounds with a 1 pt tinted stroke |

**Contrast check** (WCAG 2.x: text needs at least 4.5:1, glyph-only uses need at least 3:1; computed from these hex values. The surfaces are the mockup values standing in for the system colors, so re-check them on device):

| Token | Appearance | Foreground | Surface | Use | Ratio | Needs | Passes |
|---|---|---|---|---|---|---|---|
| warningOrange | light | `#A84A00` | window / table row #FFFFFF | text | 5.76:1 | 4.5:1 | yes |
| warningOrange | light | `#A84A00` | alternating row #F4F5F5 | text | 5.28:1 | 4.5:1 | yes |
| warningOrange | dark | `#FFB340` | window / table row #1E1E1E | text | 9.35:1 | 4.5:1 | yes |
| warningOrange | dark | `#FFB340` | alternating row #252525 | text | 8.59:1 | 4.5:1 | yes |
| warningOrange | light | `#A84A00` | unfocused selection #DCDCDC | glyph | 4.20:1 | 3.0:1 | yes |
| warningOrange | light | `#A84A00` | orange banner tint #FFF2E0 | glyph | 5.22:1 | 3.0:1 | yes |
| warningOrange | light | `#A84A00` | sheet #FFFFFF | glyph | 5.76:1 | 3.0:1 | yes |
| warningOrange | light | `#A84A00` | Settings group (conservative) #E3E3E3 | glyph | 4.49:1 | 3.0:1 | yes |
| warningOrange | dark | `#FFB340` | unfocused selection #464646 | glyph | 5.29:1 | 3.0:1 | yes |
| warningOrange | dark | `#FFB340` | orange banner 16% over #1E1E1E | glyph | 6.61:1 | 3.0:1 | yes |
| warningOrange | dark | `#FFB340` | sheet #2A2A2A | glyph | 8.05:1 | 3.0:1 | yes |
| warningOrange | dark | `#FFB340` | Settings group #323232 | glyph | 7.19:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | window / table row #FFFFFF | text | 7.29:1 | 4.5:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | alternating row #F4F5F5 | text | 6.68:1 | 4.5:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | window / table row #1E1E1E | text | 10.45:1 | 4.5:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | alternating row #252525 | text | 9.61:1 | 4.5:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | unfocused selection #DCDCDC | glyph | 5.32:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | orange banner tint #FFF2E0 | glyph | 6.61:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | sheet #FFFFFF | glyph | 7.29:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | light | `#8F3F00` | Settings group (conservative) #E3E3E3 | glyph | 5.68:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | unfocused selection #464646 | glyph | 5.92:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | orange banner 16% over #1E1E1E | glyph | 7.39:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | sheet #2A2A2A | glyph | 9.00:1 | 3.0:1 | yes |
| warningOrange (Increase Contrast) | dark | `#FFC266` | Settings group #323232 | glyph | 8.03:1 | 3.0:1 | yes |
| failure red | light | `#C4001A` | window / table row #FFFFFF | text | 6.25:1 | 4.5:1 | yes |
| failure red | light | `#C4001A` | alternating row #F4F5F5 | text | 5.72:1 | 4.5:1 | yes |
| failure red | light | `#C4001A` | sheet #FFFFFF | text | 6.25:1 | 4.5:1 | yes |
| failure red | dark | `#FF6961` | window / table row #1E1E1E | text | 5.91:1 | 4.5:1 | yes |
| failure red | dark | `#FF6961` | alternating row #252525 | text | 5.43:1 | 4.5:1 | yes |
| failure red | dark | `#FF6961` | sheet #2A2A2A | text | 5.09:1 | 4.5:1 | yes |
| failure red | light | `#C4001A` | unfocused selection #DCDCDC | glyph | 4.55:1 | 3.0:1 | yes |
| failure red | dark | `#FF6961` | unfocused selection #464646 | glyph | 3.35:1 | 3.0:1 | yes |
| info accent glyph (decorative) | light | `#007AFF` | info banner tint #F1F5FD | glyph | 3.68:1 | 3.0:1 | yes |
| info accent glyph (decorative) | dark | `#0A84FF` | info banner accent 12% over #1E1E1E | glyph | 3.99:1 | 3.0:1 | yes |
| primary label (banner title) | light | `#1D1D1F` | info banner tint #F1F5FD | text | 15.40:1 | 4.5:1 | yes |
| secondary label (banner detail, 55%) | light | `rgba` | info banner tint #F1F5FD | text | 4.66:1 | 4.5:1 | yes |
| primary label (banner title) | dark | `#F5F5F7` | info banner accent 12% over #1E1E1E | text | 13.38:1 | 4.5:1 | yes |
| secondary label (banner detail, 60%) | dark | `rgba` | info banner accent 12% over #1E1E1E | text | 6.20:1 | 4.5:1 | yes |
| warningOrange (text, reference only; not used there) | light | `#A84A00` | unfocused selection #DCDCDC | ref | 4.20:1 | 4.5:1 | n/a (word uses primary label here) |
| warningOrange (text, reference only; not used there) | dark | `#FFB340` | unfocused selection #464646 | ref | 5.29:1 | 4.5:1 | n/a (word uses primary label here) |

For reference, system orange `#FF9500` on white is 2.20:1, which is why a named token is used instead of `.orange`. Checkboxes and switches are system controls in the system accent color; secondary-label text and the decorative green glyph are system colors and aren't the only signal.

**Typography** (system text styles only, so Dynamic Type applies): table rows `.body` (13); Folder column `.body` secondary; Size `.body` with `.monospacedDigit()`; footer and banner detail `.subheadline` (11); banner title `.body`; sheet title `.title3` semibold (15); sheet labels `.body` right-aligned secondary; alert title and text are the system `NSAlert` styles; empty-state title is the `ContentUnavailableView` default; Settings help `.subheadline` secondary. No custom fonts.

**Materials:** the standard window background and unified toolbar. Banners are content-layer tints, not glass or vibrancy. Sheets and the alert use the system material. Don't add `glassEffect` anywhere: the floor is macOS 15, and HIG keeps Liquid Glass out of the content layer.

## 13. Settings (⌘,)

A `Settings` scene with **one “General” pane and no toolbar** (family convention): the window title is “General”, minimize and zoom are dimmed, 500 pt wide with content height, a grouped `Form` with mini switches.

| Section | Control | Default | Phase | Help text |
|---|---|---|---|---|
| Scanning | **Scan child folders** (switch) | **On** | 1 | “Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped.” |
| Optimizing | **Move originals to Trash** (switch) | **Off** | 2 | Off: “Off: each original moves to an Originals folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex.” On: a warning line with a warningOrange `exclamationmark.triangle.fill` glyph and primary-label text: “Originals go to the Trash instead of an Originals folder. Emptying the Trash deletes them for good. Drives with no Trash (many network and external drives) keep using an Originals folder.” |
| **Cancel** | **Cancel finishes the current file first** (switch) | **Off** | 2 | “Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way.” |

There's no mkclean path setting (the binary is bundled) and no cache setting. The Optimizing and Cancel sections aren't shown in Phase 1. Changing a setting while optimizing applies to the next run or Stop, and an open sheet updates live. The pane grows from about 150 pt (Phase 1, Scanning only) to about 360 pt including the title bar in Phase 2 (about 380 pt with the Trash warning showing); let `Form` size it, don't hard-code.

## 14. Accessibility

**Color is never the only signal.** Every status has a glyph, a word and a tooltip. Failures add their own glyph and words, and banners have an icon and text.

**VoiceOver:**
- The Cues cell label comes from §5; glyphs are hidden from VoiceOver. Each row reads in column order, with custom actions “Show in Finder” and, in Phase 2, “Include” / “Exclude” for the checkbox.
- The checkbox: label “Include ‹name›”, value “checked” / “unchecked” / “not selectable” (§4.7).
- Toolbar labels match their visible text. Optimize Selected… has the value “5 checked”. Stop reads “Stop scanning” or “Stop optimizing”; the dimmed state reads “Stopping”.
- The filter reads “Filter, All Files” / “Needs Optimization, 7 files”.
- Progress: label “Scan progress”, value “812 of 2,431 files”. While optimizing: “Optimize progress”, value “3 of 5 files”.
- Banners post an announcement when they appear (“Optimized 5 files.”, “4 of 5 files couldn't be optimized.”, the no-Trash note).
- The sheet's default button label includes the count. The quit alert is read by the system.

**Accessibility identifiers:**

| Area | Identifiers |
|---|---|
| Toolbar | `cueflux.toolbar.chooseFolder`, `cueflux.toolbar.scan` (also when it shows Stop), `cueflux.toolbar.filter`, `cueflux.toolbar.optimize` (also when it shows Stop or Stopping) |
| Main view | `cueflux.emptyState`, `cueflux.readyState`, `cueflux.table`, `cueflux.table.checkbox`, `cueflux.table.name`, `cueflux.table.folder`, `cueflux.table.size`, `cueflux.table.cues`, `cueflux.footer.summary`, `cueflux.footer.progress` |
| Banners | `cueflux.banner.success`, `cueflux.banner.error`, `cueflux.banner.warning`, `cueflux.banner.dismiss`, `cueflux.banner.showInFinder`, `cueflux.banner.noTrash`, `cueflux.banner.noTrash.dismiss` |
| Sheet | `cueflux.optimizeSheet`, `.files`, `.space`, `.originals`, `.trashWarning`, `.cancel`, `.confirm` (each prefixed `cueflux.optimizeSheet`) |
| Quit alert | `cueflux.quitAlert`, `cueflux.quitAlert.finish`, `cueflux.quitAlert.quit`, `cueflux.quitAlert.cancel` |
| Menus | `cueflux.menu.selectAllOptimizable`, `cueflux.menu.deselectAll`, `cueflux.menu.exportCSV` |
| Settings | `cueflux.settings.scanChildFolders`, `cueflux.settings.moveOriginalsToTrash`, `cueflux.settings.trashWarning`, `cueflux.settings.cancelFinishesCurrentFile` |

**Other:**
- **Reduce Motion:** no row insertion or removal animation when the filter toggles or rows stream in. Banners appear without sliding. Progress bars are fine.
- **Increase Contrast:** use the high-contrast `warningOrange`. Banner strokes go to 2 pt.
- **Keyboard:** Full Keyboard Access reaches every control. After a scan, the table takes focus. Return in the sheet confirms and Esc cancels. Space toggles checkboxes (§4.4).
- **Voice Control:** visible labels are the names. Dismiss buttons are labeled “Dismiss”.
- **No time limits:** banners never auto-dismiss.

## 15. App icon

**The current icon is v5** (per macOS Dev (test), Dec 5, 2026, built from v4), **pending Arezhik saying to ship it.** It was designed separately and isn't redesigned here. It replaces the v2 Front Marker (no longer the pick) and the options round that v3 pointed to.

**Files**
- Design Bot's finals: [`app-icon-v5/`](app-icon-v5/) in `deliverables/cueflux-v1/` (master, preview sheet, rationale, `AppIcon.appiconset`, `small-art/`, `layers/`).
- macOS Dev handoff: the folder `2026-12-05_from-design-bot_cueflux-ui_v5/` in the macOS Dev (test) inbox, with its cover note `2026-12-05_from-design-bot_cueflux-ui_v5.md` and its own SHA-256 manifest. The icon rasters there are the same files; this contract doesn't copy or change them.

**What the icon is**
- A **bronze plate** `#EBA43A` → `#8A4310`, a graphite gantry crane, a white cluster-block track, a **hot bronze cue block** hanging just above the track on the hoist line and hook, with **three short horizontal motion lines** on its right (it slides left toward the front), and a **cooled dark steel-bronze block** already at the front.
- The earlier ghosted marker and curved sweep arrow are gone.
- **Small sizes:** 64 px drops the floor feet and the block insets. 32 px also drops the third motion line, the trolley plate and the hook. 16 px drops all motion lines and the cooled block (portal frame, hot block and three white blocks only).

**Color**
- **The CueFlux family color is forge bronze** `#EBA43A` → `#8A4310` (per macOS Dev (test)). It's an icon and family color only. **The app UI doesn't use it:** the UI keeps the system accent and the §12 tokens, and orange (`warningOrange`) stays reserved for flagged rows. No mockup changes because of the icon.
- Bronze sits in the same warm range as MKVForge's crimson and orange. The icon handoff notes it separates by shape and by its dark cooled block.

**Format (decided, per macOS Dev (test), Dec 5, 2026):** ship **only the standard `AppIcon.appiconset`**, with **no Icon Composer `.icon` variants for now.** Revisit when someone asks for them.

**Other**
- The quit-alert mockup still shows a neutral placeholder tile where the icon goes. It isn't the icon and wasn't redrawn.
- Archived and not part of any handoff: the v2 Front Marker (`archive/cueflux-v1/app-icon-v2-front-marker/`).

## 16. The #14 network read gate

Per macOS Dev (test), the #14 per-volume read gate applies to the scan. **No UI change is needed beyond the banner in §7.** The existing scanning footer (“Checking 812 of 2,431 files · ‹folder›” with a progress bar) already covers a drive that is read more slowly or in turn, and there's no new control, state, setting or copy. (I didn't read PR #92; this rests on the note.) The only drive-dependent UI is the no-Trash banner, the matching sheet row and the Settings help text.

## 17. HIG citations (exact quotes, checked with `designkit cache-quote` against `sources/designkit-cache/`)

| # | Quote | Page (section) | Applied to |
|---|---|---|---|
| 1 | “Provide a useful title for each window.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Titles) | Title = folder name, subtitle = path |
| 2 | “Make sure the meaning of each control is clear.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Actions) | Text + symbol toolbar buttons |
| 3 | “Avoid creating custom window UI.” | [windows](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/windows.json) (Best practices) | Standard window, toolbar, sheet and alert |
| 4 | “Use descriptive column headings in a multicolumn table.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (Content) | Name / Folder / Size / Cues |
| 5 | “let people click a column heading to sort a table view based on that column.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Sortable columns, default Name |
| 6 | “Let people resize columns.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Resizable, restored widths |
| 7 | “Consider using alternating row colors in a multicolumn table.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Alternating rows |
| 8 | “Use switches, checkboxes, and radio buttons in the window body, not the window frame.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (macOS) | Checkboxes in the table body; none in the toolbar or footer |
| 9 | “In an editable checklist, a checkbox can appear without a title or any additional content.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | Row checkbox column with no header title |
| 10 | “Accurately reflect a checkbox’s state in its appearance.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | Checked / unchecked / disabled-unchecked states; no mixed header |
| 11 | “Within a grouped form, consider using a mini switch to control the setting in a single row.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Switches) | Settings mini switches |
| 12 | “When possible, use a determinate progress indicator.” | [progress-indicators](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/progress-indicators.json) (Best practices) | Scan and optimize footer bars |
| 13 | “When possible, switch a progress bar from indeterminate to determinate.” | [progress-indicators](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/progress-indicators.json) (Best practices) | Counting files → Checking n of M |
| 14 | “When it’s feasible, let people halt processing.” | [progress-indicators](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/progress-indicators.json) (Best practices) | Stop while scanning and optimizing |
| 15 | “A sheet helps people perform a scoped task that’s closely related to their current context.” | [sheets](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/sheets.json) (Sheets) | Optimize Selected… as a sheet |
| 16 | “The Cancel (or Close) button dismisses a sheet without saving any changes.” | [sheets](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/sheets.json) (Anatomy) | Cancel / Optimize N Files |
| 17 | “Aim to keep modal tasks simple, short, and streamlined.” | [modality](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/modality.json) (Best practices) | Sheet confirms only; the run happens in the window |
| 18 | “Use alerts sparingly.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Best practices) | Only the quit-while-optimizing alert |
| 19 | “Avoid using an alert merely to provide information.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Best practices) | No-Trash note, Done and errors as inline banners |
| 20 | “Always place the default button on the trailing side of a row or at the top of a stack.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Buttons) | Finish Current File on top, default |
| 21 | “Always use the title “Cancel” for a button that cancels an alert’s action.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Buttons) | Quit alert's Cancel |
| 22 | “Provide alternative ways to cancel an alert when it makes sense.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Buttons) | Esc and ⌘. cancel the quit alert |
| 23 | “When it makes sense, confirm that a significant action or task has completed.” | [feedback](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/feedback.json) (Best practices) | Done banner |
| 24 | “Show people when a command can’t be carried out and help them understand why.” | [feedback](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/feedback.json) (Best practices) | Failed tags + reasons; space error in sheet |
| 25 | “Consider integrating status feedback into your interface.” | [feedback](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/feedback.json) (Best practices) | Footer status, Cues column, no-Trash banner |
| 26 | “Minimize the number of settings you offer.” | [settings](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/settings.json) (Best practices) | Three switches only |
| 27 | “Aim to provide default settings that give the best experience to the largest number of people.” | [settings](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/settings.json) (Best practices) | Child folders on, Trash off, Cancel immediate |
| 28 | “people often use the standard Command-Comma (,) keyboard shortcut” | [settings](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/settings.json) (Best practices) | Settings… ⌘, |
| 29 | “Use app menus and keyboard shortcuts to give people convenient ways to create and open documents.” | [file-management](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/file-management.json) (Creating and opening files) | Choose Folder… ⌘O, Open Recent |
| 30 | “Show people when a menu item is unavailable.” | [menus](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/menus.json) (Labels) | Dimmed, not hidden, menu items |
| 31 | “Always show the same set of menu items.” | [the-menu-bar](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/the-menu-bar.json) (Best practices) | Select All Optimizable / Deselect All always present |
| 32 | “Support Full Keyboard Access when possible.” | [keyboards](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/keyboards.json) (Best practices) | Every action in menus and keyboard; Space toggles |
| 33 | “Convey information with more than color alone.” | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) (Vision) | Glyph + word + tooltip per status |
| 34 | “Describe your app’s interface and content for VoiceOver.” | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) (Vision) | Cues cell labels, checkbox labels, announcements |
| 35 | “Be cautious with fast-moving and blinking animations.” | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) (Cognitive) | Reduce Motion: no row animations |
| 36 | “Prefer system-defined colors.” | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) (Vision) | System red/green/accent; one named orange where system orange fails contrast |
| 37 | “Avoid using the same color to mean different things.” | [color](https://developer.apple.com/design/human-interface-guidelines/color) (Best practices) | Orange = needs optimization; red = failed; blue = information |
| 38 | “Make sure all your app’s colors work well in light, dark, and increased contrast contexts.” | [color](https://developer.apple.com/design/human-interface-guidelines/color) (Best practices) | Light/dark/Increase Contrast token values |
| 39 | “Ensure that your app looks good in both appearance modes.” | [dark-mode](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/dark-mode.json) (Best practices) | Every state in light and dark |
| 40 | “Use font sizes that most people can read easily.” | [typography](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/typography.json) (Ensuring legibility) | System text styles, 13 pt body |
| 41 | “Don’t use Liquid Glass in the content layer.” | [materials](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/materials.json) (Liquid Glass) | Banners are tints, not glass |

All pages were cached under 90 days ago (retrieval dates in `sources/designkit-cache/*/metadata.json`; typography, materials and sheets were fetched 2026-12-05 for v1). No new fetch was needed for v2.

## 18. Open questions for Arezhik

**The UI questions are resolved** (per macOS Dev (test), Dec 5, 2026): the no-Trash banner shows only when “Move originals to Trash” is on (§7), and the name “Optimize Selected…” stays (§2). The icon questions carried over from the v5 icon handoff:

1. **Ship the v5 icon?** *Default: yes.*
2. **Make an Icon Composer `.icon` later?** *Default: not now; the standard `AppIcon.appiconset` only.*

## 19. Assumptions

- **A1** macOS 15+ SwiftUI, universal, as the brief and epic say. No Liquid Glass APIs.
- **A2** I didn't read the plan file, the repo, `projects/`, `repos/`, any app source or any PR code (including PR #92). I worked from the brief, the public issues, v1, notes.md, the MKVForge deliverables and Arezhik's answers as relayed.
- **A3** If mkclean's progress can't be read, each file shows an indeterminate spinner with an overall “n of M” bar. The mockup shows the % version.
- **A4** Space needed ≈ the largest checked file on each drive plus headroom (+0.5 GB in the mockups). Core supplies the real figure.
- **A5** mkclean's default mode writes Cues for files that have none, so Missing can be optimized. Verify catches it if not.
- **A6** The Folder column shows the path relative to the chosen folder; top-level files show the folder's name.
- **A7** The sample data is made up (titles in the library's real category folder names). It's not a scan.
- **A8** The mockup window is 1120 × 680 pt for legibility. The spec default is 900 × 600.
- **A9** Sizes are decimal, as Finder shows them.
- **A10** Contrast surfaces are the mockup's stand-ins for system colors. On a focused selection, status content goes white; on an unfocused one, words use the primary label color and glyphs keep their color.
- **A11** The mockups show the finished Phase 2 app; the Phase tags show what ships when. Phase 1: scan, results, filter, Settings › Scanning (no checkbox column, no Optimize item, no banner). Phase 2: checkboxes, banner, Optimize, sheet, Stop, Cancel setting, quit confirm, Done, errors. Phase 3: Export CSV only.
- **A12** MKVForge's draft Option-key cancel override isn't included (§9.2).
- **A13** Closing the main window quits the app, so the quit confirmation covers it (§1).
- **A14** The alert's Quit button isn't destructive-styled (no user data is lost); MKVForge's is (§9.3).
- **A15** A click on a checkbox toggles only that row and leaves the highlight alone.
- **A16** Core reports “drive has no Trash” per drive; the UI doesn't work it out.
- **A17** Drive names in copy are the names Finder shows.
- **A18** The *Folder chosen* mockup has the same content as v1; the PNG was re-rendered with the v2 caption strip, so it is not byte-identical to v1.
- **A19** The app icon in the quit-alert mockup is a placeholder tile, not the icon and not a proposal. The mockups weren't redrawn for v5.
- **A20** (v3) The no-Trash banner reacts live to the Settings switch (appears when turned on, disappears when turned off) and a dismissal survives that toggling for the folder. Only the Settings window changes the switch, and it's open beside the main window.
- **A21** (v3, kept in v4) Only `AppIcon.appiconset` ships; no `.icon` variants (§15).
- **A22** (v3) The 28 copied PNGs keep their v2 caption strip (“CueFlux v2 · …”) because they're unchanged; only *Results* and *Results, no-Trash drive banner* were re-rendered and say v3.
- **A23** (v4) v5 is the current icon, pending Arezhik saying to ship it. Until he does, nothing here is final for the icon, and the contract's UI decisions don't depend on it.
- **A24** (v4) Forge bronze `#EBA43A` → `#8A4310` is the icon's family color only; the app UI doesn't adopt it (§15, §12).

## 20. Ready-to-post comment for #93 (for macOS Dev (test) to post; not posted)

```markdown
**Design contract v4 — CueFlux UI (Design Bot, 2026-12-05)** — icon reference updated to v5 (per macOS Dev (test), Dec 5, 2026). All v3 UI decisions are unchanged. Still a proposal; implementation stays blocked until Arezhik approves and names a phase.

- **Icon v5 is the current icon**, pending Arezhik saying to ship it. Bronze plate `#EBA43A` → `#8A4310`, graphite gantry crane, white cluster-block track, a hot cue block hanging on the hoist line with three motion lines (sliding left), and a cooled block at the front. 64/32/16 px simplify progressively (16 px: portal, hot block, three white blocks). Files: `deliverables/cueflux-v1/app-icon-v5/` in Design Bot's folder and `2026-12-05_from-design-bot_cueflux-ui_v5/` in the macOS Dev inbox.
- **Family color: forge bronze** (icon and family color only; the app UI keeps the system accent, and orange stays for flagged rows).
- **Ship only `AppIcon.appiconset`**, no Icon Composer `.icon` variants for now.
- Unchanged from v3: no-Trash banner only when "Move originals to Trash" is on; "Optimize Selected…" kept (acts on checked rows); folder picker only; row checkboxes (End/Missing/Corrupt start checked; Front/Unreadable disabled; Select All Optimizable / Deselect All; Space toggles); immediate Stop plus "Cancel finishes the current file first"; quit confirmation; File › Export CSV… (⇧⌘E) with an automatic cache; #14 gate needs no UI beyond the banner.

Open questions (defaults): 1 ship the v5 icon [yes] · 2 Icon Composer `.icon` later [not now].

Design only; Design Bot did not read the repo, plan file, or any PR code.
```
