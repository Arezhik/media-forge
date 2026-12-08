# Recast v1 UI design contract (2026-12-07)

**From:** Design Bot · **For:** macOS Dev, on behalf of Arezhik · **App:** Recast (media-forge `Apps/Recast`, `com.arezhik.Recast`)
**Status:** v1 proposal, not yet approved by Arezhik. The request itself was approved by Arezhik (per macOS Dev). Design only.
**Target:** native macOS 15+, SwiftUI, universal (brief). No Liquid Glass APIs in the content layer.

**Inputs:** the brief (`inbox/processed/2026-12-07_from-macos-dev_recast-v1-ui-contract.md`), Arezhik's mockup (`inbox/2026-12-07_recast-mockup.jpg`, dark mode, 1792 × 1008), the rename-app plan v2 (macOS Dev (test) deliverables, rename-app folder, `2026-12-07_rename-app-plan.md`, §6 UI outline and §7 contract list, plus the reference-script findings in §1), the family conventions in my notes.md (shared `warningOrange`, failure red, banner styles, accessibility-ID style), the CueFlux v5.2 and MKVForge rename-suggestions contracts as structural templates, and the cached Apple HIG pages in `sources/designkit-cache/`. **I did not read the repo, the macOS Dev `projects/` or `repos/` folders, any app source, or any PR code.** Nothing was posted to GitHub and no messages were sent. The mockups are design renders with the mockup's own sample data, not screenshots.

**Rule from the brief:** keep every mockup element as shown; only add the missing states. Arezhik's decisions in the brief override the plan where they differ.

---

## 1. Window and layout

| Item | Spec |
|---|---|
| Window title | **Recast**, centered in a plain title bar (no toolbar; the mockup has none). |
| Size | Opens at **960 × 600 pt**. Minimum **720 × 460 pt**. Resizable in both directions. Position and size are restored on relaunch (`.defaultSize`, window frame autosave), like the other apps. The mockups use a 1120 × 660 pt window so they are easy to read; the proportions follow Arezhik's mockup. |
| Order, top to bottom | Title bar · path-button row (two labeled buttons side by side) · **banner slot** · table · bottom bar with **Rename…** at the trailing end. |
| Banner slot | Between the path buttons and the table, full width inside the 24 pt side insets. Empty when there is nothing to report; when a banner appears the table shrinks. One banner at a time (see §5). |
| Insets | 24 pt at the sides; 24 pt from the title bar to the labels; 20 pt between the two path columns; 20 pt from the path buttons (or banner) to the table; bottom bar 86 pt tall. |
| Background | Standard window background. Dark in Arezhik's mockup is close to `#151618`; the mockups use that value. |

### 1.1 Path buttons (mockup elements, unchanged)

| Item | Spec |
|---|---|
| Labels | **Source Names** (leading) and **Target Files** (trailing), bold, 15 pt, above each button, left-aligned with a 6 pt inset. |
| Button | A rounded rectangle (10 pt radius) with a subtle fill and 1 pt stroke. Inside, leading to trailing: a filled folder icon (light blue in dark mode, `#7BBDEE`; a darker blue `#2478BA` in light mode for contrast), the path at 17 pt, a flexible spacer, and a trailing `chevron.right` in gray. Height 62 pt in the mockups. |
| Action | Clicking opens the system open panel, folders only (`NSOpenPanel`, `canChooseDirectories = true`, `canChooseFiles = false`). The chevron is part of the button and signals that it opens a chooser. |
| Path text | The full POSIX path (for example `/Volumes/DRM Free 4/Cheers`). **Middle** truncation, so the volume and the last folder both stay visible. Tooltip (`.help`) shows the full path. |
| Before a folder is picked | The buttons read **Choose Source Folder…** and **Choose Target Folder…** (approved). The text uses the secondary label color; the folder icon and chevron stay. |
| Keyboard | File › Choose Source Folder… **⌘O**, File › Choose Target Folder… **⇧⌘O**. |
| Changing a folder | Choosing a new folder for either side clears the current banner and rebuilds the preview. |

## 2. Table (mockup elements, unchanged)

A rounded container (10 pt radius, 1 pt stroke) holding a SwiftUI `Table`.

| Column | Header | Content | Notes |
|---|---|---|---|
| Current Name | **Current Name** + sort glyph | The target file's current name | **Sortable.** The glyph in the mockup is the double chevron ⇅ (unsorted). Once sorted, the system shows the direction chevron. |
| (arrow) | none | `arrow.right`, gray, centered | A narrow, fixed 52 pt middle column. It is decorative (hidden from VoiceOver). The vertical divider sits on its trailing edge, as in the mockup. |
| New Name | **New Name** | The computed new name | Not sortable. Clash rows add a second line under the name: red warning triangle + short reason (§6). |

- **Rows:** 52 pt tall in the mockups (the mockup is spacious); clash rows keep the same height because the reason line fits under the name at 13 pt.
- **Row separators:** hairlines between rows, as in the mockup. No alternating row colors (the mockup has none).
- **Scroll bar:** the system overlay/legacy scroll bar on the trailing side, as in the mockup.
- **Sorting is display-only (approved):** clicking Current Name toggles ascending and descending for display only. **The pairing never changes**: row *i* still pairs the same target file with the same source name, so the New Name in each row moves with it. The underlying order is the script's plain-`sort` order.
- **Columns:** both name columns are resizable by dragging the divider; widths are remembered. Names truncate in the middle if a column is too narrow, with the full name in a tooltip.
- **Selection:** rows can be selected (standard highlight) but there are no row actions in v1. Selection is used after Undo to show the restored rows (§8).
- **Placeholder (no preview):** centered in the table body, secondary color: **Pick both folders to preview renames** (approved) before both folders are picked. While an error banner is showing, the table body is empty (the banner explains why).

## 3. Rename… button (mockup element, unchanged)

- Prominent blue push button titled **Rename…**, bottom right in the bottom bar. The ellipsis means a confirm step follows (HIG buttons: “Append a trailing ellipsis to the title when a push button opens another window, view, or app.”).
- Default button of the window (Return) when enabled.
- **Disabled** when: either folder isn't picked; an error banner is showing; any clash exists; a rename is running; or, after a successful rename, every file already has its new name (until Undo, Rescan, or a folder change).
- Action: opens the confirm sheet (§7). It never renames directly.

## 4. States

Mockups are in `mockups-v1/` (light and dark). Sample data is the data in Arezhik's mockup.

| # | State | What shows | Rename… | Light | Dark |
|---|---|---|---|---|---|
| 1 | **Empty, no folders chosen** | Buttons read “Choose Source Folder…” / “Choose Target Folder…”; table placeholder “Pick both folders to preview renames” | Disabled | [light](mockups-v1/2026-12-07_recast_empty_light.png) | [dark](mockups-v1/2026-12-07_recast_empty_dark.png) |
| 2 | **Normal preview** | Arezhik's mockup with the title “Recast”: both paths, four paired rows, sort glyph, arrows, scroll bar | Enabled | [light](mockups-v1/2026-12-07_recast_preview_light.png) | [dark](mockups-v1/2026-12-07_recast_preview_dark.png) |
| 3 | **Error banner (count mismatch)** | Red banner: “File count mismatch.” / “Source Names has 6 files; Target Files has 4 files. The counts must match to pair them.” + **Rescan**. Table empty. | Disabled | [light](mockups-v1/2026-12-07_recast_error-count-mismatch_light.png) | [dark](mockups-v1/2026-12-07_recast_error-count-mismatch_dark.png) |
| 4 | **Clash rows** | Red banner “2 name clashes.” / “Rename… stays off until a Rescan comes back clean.” + **Rescan**. Each clashing row has a red `exclamationmark.triangle.fill` and “Same new name as another row” under its New Name. | Disabled | [light](mockups-v1/2026-12-07_recast_clash-rows_light.png) | [dark](mockups-v1/2026-12-07_recast_clash-rows_dark.png) |
| 5 | **Confirm sheet** | Sheet attached under the title bar: “Rename 4 files in Scratch 1 6TB?” with **Cancel** and **Rename** (default) | — | [light](mockups-v1/2026-12-07_recast_confirm-sheet_light.png) | [dark](mockups-v1/2026-12-07_recast_confirm-sheet_dark.png) |
| 6 | **Success with Undo** | Green banner “Renamed 4 files” + **Undo**. The table keeps showing the applied renames. | Disabled (nothing left to change) | [light](mockups-v1/2026-12-07_recast_success-undo_light.png) | [dark](mockups-v1/2026-12-07_recast_success-undo_dark.png) |
| 7 | **Failure, files put back** | Red banner “Couldn’t rename the files. All 4 files were put back to their original names.” / ““Scratch 1 6TB” is read-only.” + **Rescan**. Preview rows stay. | Enabled (can try again) | [light](mockups-v1/2026-12-07_recast_failure-rolled-back_light.png) | [dark](mockups-v1/2026-12-07_recast_failure-rolled-back_dark.png) |

**States specified but not mocked** (they reuse the layouts above):

| State | What shows |
|---|---|
| Only one folder picked | The picked button shows its path; the other keeps “Choose … Folder…”. Table placeholder stays “Pick both folders to preview renames”. Rename… disabled. |
| Error: a path isn't a folder (moved, deleted, ejected volume, or a file) | Red banner, **Source Names** or **Target Files** named: “The Source Names folder can’t be found.” / ““/Volumes/DRM Free 4/Cheers” isn’t a folder or isn’t available.” + **Rescan**. If both are bad, one banner with two lines, one per folder. |
| Error: an empty folder | Red banner: “The Source Names folder is empty.” / “No files found in “Cheers”.” If both are empty: “Both folders are empty.” + **Rescan**. (Arezhik's decision: the banner says which folder; this overrides the script's “one or both directories”.) |
| Renaming in progress | Rename… shows a small progress indicator and is disabled; path buttons disabled. For the 4-file sample this is momentary. |
| After Undo | Green banner “Rename undone. 4 files have their original names again.” (no button). Preview rows return to the pre-rename state. Rename… enabled. |

## 5. Banners

All banners sit in the banner slot between the path buttons and the table. They are inline content, not alerts (HIG alerts: “Avoid using an alert merely to provide information.”).

| Banner | Style | Glyph | Title | Detail | Button |
|---|---|---|---|---|---|
| Error (not a folder, empty, count mismatch) | Red tint, 1 pt tinted stroke | `xmark.octagon.fill`, failure red | Names the folder and the problem | Counts or path | **Rescan** |
| Clash | Red tint | `exclamationmark.triangle.fill`, failure red | “N name clashes.” (singular “1 name clash.”) | “Rename… stays off until a Rescan comes back clean.” | **Rescan** |
| Success | Green tint | `checkmark.circle.fill`, green | “Renamed N files” (singular “Renamed 1 file”) | none | **Undo** |
| Failure | Red tint | `xmark.octagon.fill`, failure red | “Couldn’t rename the files. All N files were put back to their original names.” | The reason (system error text, e.g. ““Scratch 1 6TB” is read-only.”) | **Rescan** |
| Undone | Green tint | `arrow.uturn.backward.circle.fill`, green | “Rename undone. N files have their original names again.” | none | none |

- **Partial rollback:** if some files could not be put back, the title is “Couldn’t rename the files. M of N files were put back.” and the detail lists where the others are (““Cheers Season Five Disc 1_t02.mov” is now “Cheers S05E03 - The Cape Cad.mov”.”). Open question Q3.
- **Dismissal:** banners have no Dismiss button and never time out. A banner is replaced by the next banner, or cleared by Rescan, a folder change, Undo (success banner), or the next Rename….
- **Rescan** re-reads both folders and rebuilds the preview, errors and clash checks. It is also File › Rescan **⌘R**.
- **Priority when several apply:** error > failure > clash > success/undone. Only one banner shows.

## 6. Clashes (approved: block until a clean Rescan)

A row is a clash when applying the plan would lose data or produce two files with one name:

1. **Duplicate new name:** two or more rows get the same new name. Reason: **Same new name as another row**.
2. **Would overwrite a file that stays:** the new name is the current name of a target file that isn't moving away (its own new name equals its current name), or of an item in the target folder that isn't part of the pairing. Reason: **Would overwrite an existing file**.
3. **Chains and swaps** (A → B while B → C, or A → B and B → A) are **not** clashes if the app renames in two phases through temporary names (plan O2). If it renames one by one like the script, chains and swaps are clashes too. Open question Q1.

- **Look:** red `exclamationmark.triangle.fill` (failure red) plus the reason in failure red, 13 pt medium, on a second line under the New Name. The new name itself stays in primary text and isn't truncated to make room for the reason.
- The banner counts **rows** with a clash.
- Rename… stays disabled until a **Rescan** comes back clean (approved). Choosing a different folder also rechecks.
- Case-insensitive volumes: names that differ only in case count as the same name, except when a file only changes its own case.

## 7. Confirm sheet (approved)

- Opens from Rename… (button or File › Rename…, Return when Rename… is enabled).
- Title: **Rename N files in <folder>?** where <folder> is the **name** of the Target Files folder (last path component), for example “Rename 4 files in Scratch 1 6TB?”. Singular: “Rename 1 file in Scratch 1 6TB?”.
- Informative text (my addition, A6): “The files in the Target Files folder are renamed to the sorted names from the Source Names folder. The Source Names folder isn’t changed.”
- Buttons: **Cancel** (Esc, ⌘.) and **Rename** (Return, default, trailing). The app icon sits at the leading side, as in a standard macOS sheet; the mockups show a placeholder tile because no Recast icon was requested.
- **N** counts the rows whose new name differs from the current name. If every row is unchanged, Rename… is disabled, so the sheet never says “Rename 0 files”.
- Right before renaming, the app rechecks for errors and clashes. If something changed since the preview, the sheet closes and the matching banner appears; nothing is renamed.

## 8. Undo (approved: Undo button in the success banner)

- **Undo** in the green success banner runs the reverse plan: each renamed file goes back to its original name.
- Also **Edit › Undo Rename ⌘Z** and **Redo Rename ⇧⌘Z** (HIG: “Place undo and redo commands in the Edit menu…”). The banner button and the menu item are the same action.
- **Result shown** (HIG: “Show the results of an undo or redo”): the banner changes to “Rename undone. N files have their original names again.”, the preview returns to the pre-rename rows, and the restored rows are selected.
- **If a file changed since the rename** (moved, deleted, or its original name taken): that file is skipped, and the banner reads “Rename undone. M of N files have their original names again.” with a detail line naming the skipped files.
- **Lifetime:** the session. Undo is dropped when either folder changes or the app quits (MKVForge convention).
- After Undo, Rename… is enabled again.

## 9. Menus and keyboard shortcuts

| Menu | Items |
|---|---|
| Recast | About Recast · — · Services · — · Hide Recast ⌘H · Hide Others ⌥⌘H · Show All · — · Quit Recast ⌘Q. No Settings… (no settings in v1, §10). |
| File | **Choose Source Folder…** ⌘O · **Choose Target Folder…** ⇧⌘O · — · **Rescan** ⌘R · **Rename…** (no shortcut; the window's default button, Return) · — · Close ⌘W |
| Edit | **Undo Rename** ⌘Z · **Redo Rename** ⇧⌘Z · — · Copy ⌘C (copies the selected rows as “current → new” text) · Select All ⌘A |
| View | Standard (Enter Full Screen ⌃⌘F). No column or sort options beyond the table header. |
| Window | Standard |
| Help | Recast Help · **Export Debug Log…** (family convention) |

Unavailable items are dimmed, never hidden (HIG menus: “Show people when a menu item is unavailable.”). Rename… is dimmed in the same cases as the button (§3). Undo Rename is dimmed when there is nothing to undo.

## 10. Settings

**None in v1.** No Settings window and no Settings… item.

## 11. Strings list

| ID (suggested) | String |
|---|---|
| window-title | Recast |
| source-label | Source Names |
| target-label | Target Files |
| source-choose | Choose Source Folder… |
| target-choose | Choose Target Folder… |
| table-current | Current Name |
| table-new | New Name |
| table-placeholder | Pick both folders to preview renames |
| rename-button | Rename… |
| banner-error-mismatch-title | File count mismatch. |
| banner-error-mismatch-detail | Source Names has %1$d files; Target Files has %2$d files. The counts must match to pair them. |
| banner-error-empty-one | The Source Names folder is empty. / The Target Files folder is empty. |
| banner-error-empty-both | Both folders are empty. |
| banner-error-notFolder-title | The Source Names folder can’t be found. / The Target Files folder can’t be found. |
| banner-error-notFolder-detail | “%1$@” isn’t a folder or isn’t available. |
| banner-clash-title | %d name clashes. / 1 name clash. |
| banner-clash-detail | Rename… stays off until a Rescan comes back clean. |
| row-clash-duplicate | Same new name as another row |
| row-clash-overwrite | Would overwrite an existing file |
| banner-rescan | Rescan |
| sheet-title | Rename %1$d files in %2$@? / Rename 1 file in %2$@? |
| sheet-info | The files in the Target Files folder are renamed to the sorted names from the Source Names folder. The Source Names folder isn’t changed. |
| sheet-cancel / sheet-confirm | Cancel / Rename |
| banner-success | Renamed %d files / Renamed 1 file |
| banner-undo | Undo |
| banner-undone | Rename undone. %d files have their original names again. |
| banner-undone-partial | Rename undone. %1$d of %2$d files have their original names again. |
| banner-failure-title | Couldn’t rename the files. All %d files were put back to their original names. |
| banner-failure-partial | Couldn’t rename the files. %1$d of %2$d files were put back. |
| menu-undo / menu-redo | Undo Rename / Redo Rename |

Curly quotes (“ ”) and the ellipsis character (…) are used throughout.

## 12. Color, typography, materials

**Tokens** (named adaptive colors; the surfaces are mockup values standing in for system colors, so re-check on device):

| Token | Light | Dark | Use |
|---|---|---|---|
| failure red | `#C4001A` | `#FF6961` | Error, clash and failure glyphs; clash reason text |
| success green | `#1F8A3B` | `#32D74B` | Success glyph |
| accent | system accent (`#007AFF`) | Arezhik's mockup blue `#2077E1` (dark) | Rename… and the sheet's Rename |
| folder blue | `#2478BA` (darkened from the mockup's light blue for contrast) | `#7BBDEE` (mockup) | Folder icon in the path buttons |
| `warningOrange` (shared) | `#A84A00` | `#FFB340` | **Not used in Recast v1.** Clashes block Rename…, so they use failure red (brief: “red warning icon”). |
| banner tints | red `#FDECEE` · green `#EAF6EC` | red 15% · green 13% over the window | Banner backgrounds |

**Contrast** (WCAG 2.x; text needs 4.5:1, non-text glyphs and shapes 3:1):

| Token | Appearance | Foreground | Surface | Use | Ratio | Needs | Passes |
|---|---|---|---|---|---|---|---|
| primary text | light | `#1D1D1F` | `#FFFFFF` | row and path text | 16.83:1 | 4.5:1 | yes |
| primary text | light | `#1D1D1F` | `#F1F1F3` | row and path text | 14.92:1 | 4.5:1 | yes |
| primary text | light | `#1D1D1F` | `#F4F4F6` | row and path text | 15.32:1 | 4.5:1 | yes |
| primary text | dark | `#D6D6D8` | `#151618` | row and path text | 12.48:1 | 4.5:1 | yes |
| primary text | dark | `#D6D6D8` | `#232425` | row and path text | 10.71:1 | 4.5:1 | yes |
| primary text | dark | `#D6D6D8` | `#1E1F21` | row and path text | 11.36:1 | 4.5:1 | yes |
| secondary text (placeholder) | light | `#707070` | `#F4F4F6` | “Choose Source Folder…” | 4.51:1 | 4.5:1 | yes |
| secondary text (placeholder) | dark | `#A1A2A3` | `#1E1F21` | “Choose Source Folder…” | 6.45:1 | 4.5:1 | yes |
| secondary text (placeholder) | light | `#707070` | `#FFFFFF` | table placeholder | 4.95:1 | 4.5:1 | yes |
| secondary text (placeholder) | dark | `#A1A2A3` | `#151618` | table placeholder | 7.08:1 | 4.5:1 | yes |
| failure red | light | `#C4001A` | `#FFFFFF` | clash reason text | 6.25:1 | 4.5:1 | yes |
| failure red | dark | `#FF6961` | `#151618` | clash reason text | 6.42:1 | 4.5:1 | yes |
| failure red | light | `#C4001A` | `#FDECEE` | error/clash banner icon | 5.48:1 | 3.0:1 | yes |
| failure red | dark | `#FF6961` | `#382223` | error/clash banner icon | 5.24:1 | 3.0:1 | yes |
| primary text on red banner | light | `#1D1D1F` | `#FDECEE` | banner title | 14.75:1 | 4.5:1 | yes |
| primary text on red banner | dark | `#D6D6D8` | `#382223` | banner title | 10.18:1 | 4.5:1 | yes |
| secondary text on red banner | light | `#6F6869` | `#FDECEE` | banner detail | 4.77:1 | 4.5:1 | yes |
| secondary text on red banner | dark | `#AFA7A7` | `#382223` | banner detail | 6.27:1 | 4.5:1 | yes |
| success green | light | `#1F8A3B` | `#EAF6EC` | success banner icon | 3.97:1 | 3.0:1 | yes |
| success green | dark | `#32D74B` | `#192F1F` | success banner icon | 7.47:1 | 3.0:1 | yes |
| primary text on green banner | light | `#1D1D1F` | `#EAF6EC` | “Renamed 4 files” | 15.14:1 | 4.5:1 | yes |
| primary text on green banner | dark | `#D6D6D8` | `#192F1F` | “Renamed 4 files” | 9.86:1 | 4.5:1 | yes |
| white on accent | light | `#FFFFFF` | `#007AFF` | Rename… label (large/bold 16 pt) | 4.02:1 | 3.0:1 | yes |
| white on accent | dark | `#FFFFFF` | `#2077E1` | Rename… label (large/bold 16 pt) | 4.39:1 | 3.0:1 | yes |
| accent button vs window | light | `#007AFF` | `#FFFFFF` | button shape (non-text) | 4.02:1 | 3.0:1 | yes |
| accent button vs window | dark | `#2077E1` | `#151618` | button shape (non-text) | 4.13:1 | 3.0:1 | yes |
| folder icon (decorative) | dark | `#7BBDEE` | `#1E1F21` | path button folder | 8.13:1 | 3.0:1 | yes |
| folder icon (decorative) | light | `#2478BA` | `#F4F4F6` | path button folder | 4.28:1 | 3.0:1 | yes |
| arrow (decorative, duplicates column order) | dark | `#858687` | `#151618` | row arrow | 4.96:1 | 3.0:1 | yes |
| arrow (decorative, duplicates column order) | light | `#808080` | `#FFFFFF` | row arrow | 3.95:1 | 3.0:1 | yes |

White text on the system accent `#007AFF` is 4.02:1, which meets the 3:1 threshold for large or bold text (the Rename… label is 16 pt semibold) but not 4.5:1 for normal text. This is the standard macOS prominent-button look, kept as in the mockup.

**Typography:** system text styles. Path labels 15 pt bold; path text 17 pt; table header 14 pt bold; rows 16 pt; clash reason 13 pt medium; banner title 13 pt semibold, detail 12 pt; Rename… 16 pt semibold; sheet title 13 pt bold. The mockup's text is larger than CueFlux's 13 pt rows because Arezhik's mockup is spacious; sizes are my reading of its proportions (A2).

**Materials:** standard window and title bar; banners are content-layer tints; the sheet uses the system sheet material. No `glassEffect`.

## 13. Accessibility

**Color is never the only signal** (HIG accessibility: “Convey information with more than color alone.”): every banner has a glyph and words; clash rows have a triangle and a reason.

**VoiceOver:**
- Source Names button: label “Source Names folder”, value the full path, or “No folder chosen”. Hint “Opens a folder chooser.” The Target Files button likewise (“Target Files folder”).
- Table: each row reads “Current name ‹current›, new name ‹new›”. A clash row adds “Clash: ‹reason›”. The arrow column is hidden from VoiceOver.
- Sort: the Current Name header announces its sort state (“sorted ascending”, “sorted descending”, “not sorted”) and the hint “Changes the display order only. The pairing doesn’t change.”
- Banners are one element each (glyph hidden): “Error. File count mismatch. Source Names has 6 files; Target Files has 4 files.” A banner posts an announcement when it appears.
- Rename…: “Rename”, hint “Opens a confirmation.” When disabled, the value says why: “Choose both folders first”, “Fix the error first”, “Fix the name clashes first”, “Already renamed”.
- Success banner Undo: “Undo”, hint “Puts the original names back.”

**Accessibility identifiers** (`recast.<area>.<element>`):

| Area | Identifiers |
|---|---|
| Window | `recast.window` |
| Path buttons | `recast.source.label`, `recast.source.button`, `recast.source.path`, `recast.target.label`, `recast.target.button`, `recast.target.path` |
| Banners | `recast.banner.error`, `recast.banner.clash`, `recast.banner.success`, `recast.banner.failure`, `recast.banner.undone`, `recast.banner.rescan`, `recast.banner.undo` |
| Table | `recast.table`, `recast.table.placeholder`, `recast.table.header.current`, `recast.table.row`, `recast.table.current`, `recast.table.arrow`, `recast.table.new`, `recast.table.clash` |
| Bottom bar | `recast.rename` |
| Sheet | `recast.confirmSheet`, `recast.confirmSheet.title`, `recast.confirmSheet.cancel`, `recast.confirmSheet.confirm` |
| Menus | `recast.menu.chooseSource`, `recast.menu.chooseTarget`, `recast.menu.rescan`, `recast.menu.rename`, `recast.menu.undoRename`, `recast.menu.redoRename` |

**Keyboard:** Full Keyboard Access reaches both path buttons, the banner buttons, the table and Rename…. Return on Rename… opens the sheet; in the sheet Return confirms and Esc or ⌘. cancels. ⌘R rescans. ⌘Z / ⇧⌘Z undo and redo.

**Other:** Reduce Motion: banners appear without sliding. Increase Contrast: banner strokes go to 2 pt. No time limits: banners never auto-dismiss.

## 14. SwiftUI mapping (macOS 15+)

| Element | Suggested API (design only) |
|---|---|
| Window | `Window("Recast", id: "main")` with `.defaultSize(width: 960, height: 600)`, `.windowResizability(.contentMinSize)` and `.frame(minWidth: 720, minHeight: 460)` |
| Path button | `Button` with `.buttonStyle(.plain)` and a custom label (`Image(systemName: "folder.fill")`, `Text(path).truncationMode(.middle)`, `Spacer()`, `Image(systemName: "chevron.right")`), rounded-rectangle background |
| Table | `Table(rows, sortOrder:)` with two `TableColumn`s and a fixed-width arrow column; display-only sort applied to the row array for display only |
| Banners | Custom `HStack` in the banner slot; `.accessibilityElement(children: .combine)` |
| Rename… | `Button("Rename…").buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)` |
| Confirm | `.sheet` with title, informative text and Cancel / Rename |
| Undo | Window `UndoManager`, action name “Rename” |

## 15. App icon

Not requested as required (brief: “An app icon is optional.”). No icon is included. The sheet shows a placeholder tile.

## 16. HIG citations (exact quotes, checked with `designkit cache-quote` against `sources/designkit-cache/`)

| # | Quote | Page | Applied to |
|---|---|---|---|
| 1 | “Provide a useful title for each window” | toolbars | Window title “Recast” |
| 2 | “Avoid creating custom window UI” | windows | Standard title bar, sheet |
| 3 | “Make sure that your windows adapt fluidly” | windows | Resizable, min size, restored frame |
| 4 | “Use descriptive column headings” | lists-and-tables | Current Name / New Name |
| 5 | “When it provides value, let people click a column heading” | lists-and-tables | Sortable Current Name |
| 6 | “re-sort the data in the opposite direction” | lists-and-tables | Click again reverses display order |
| 7 | “Let people resize columns” | lists-and-tables | Resizable name columns |
| 8 | “Append a trailing ellipsis” | buttons | Rename…, Choose … Folder… |
| 9 | “use a button that has a prominent visual style” | buttons | Prominent blue Rename… |
| 10 | “A sheet helps people perform a scoped task” | sheets | Confirm sheet |
| 11 | “The Cancel (or Close) button dismisses a sheet” | sheets | Cancel |
| 12 | “Avoid using an alert merely to provide information” | alerts | Errors, clashes, results as inline banners |
| 13 | “Show people when a command can’t be carried out” | feedback | Disabled Rename… with the reason in the banner |
| 14 | “Consider integrating status feedback” | feedback | Banner slot near the table |
| 15 | “When it makes sense, confirm that a significant action” | feedback | Success banner |
| 16 | “Place undo and redo commands in the Edit menu” | undo-and-redo | Edit › Undo Rename ⌘Z |
| 17 | “Show the results of an undo or redo” | undo-and-redo | Undone banner, restored rows selected |
| 18 | “Briefly and precisely describe the operation” | undo-and-redo | “Undo Rename” |
| 19 | “Provide undo and redo buttons only when necessary” | undo-and-redo | The Undo button is in the success banner because Arezhik approved it there |
| 20 | “Convey information with more than color alone” | accessibility | Glyph + words on banners and clash rows |
| 21 | “Strive to meet color contrast minimum standards” | accessibility | Contrast table (§12) |
| 22 | “Prefer system-defined colors” | accessibility | System accent, system red and green |
| 23 | “Use app menus and keyboard shortcuts” | file-management | File › Choose … Folder… |
| 24 | “Show people when a menu item is unavailable” | menus | Dimmed, not hidden |

## 17. Assumptions

- **A1** Folder for deliverables: deliverables/recast, as named in the brief (the task text suggested a "-v1" folder). The brief governs.
- **A2** Mockup scale: the traffic lights in Arezhik's mockup are 31 px; if they are 12 pt, the mockup is about 2.6× and its window about 690 × 390 pt. I didn't rely on that; sizes are my reading of proportions, and the default 960 × 600 / minimum 720 × 460 are proposals.
- **A3** The error mockup shows the count mismatch. The empty-folder and not-a-folder errors use the same banner layout with the strings in §11.
- **A4** Clash mockup shows duplicate new names only. “Would overwrite an existing file” uses the same row treatment.
- **A5** “N” in the confirm sheet and success banner counts files whose name changes.
- **A6** The sheet's informative text is my addition; only the title and buttons were approved.
- **A7** After success, the table keeps showing the applied old → new rows until Undo, Rescan or a folder change. Rename… is disabled meanwhile.
- **A8** Failure banner includes a Rescan button (the approved error banners have one; not stated for failure).
- **A9** The app puts files back on failure (approved wording “the files were put back”), which implies rollback (plan O3) is in v1.
- **A10** Hidden files are included and sort follows the script, as in the plan; the UI doesn't show this.
- **A11** Drag and drop onto the path buttons isn't included (plan: optional).
- **A12** One folder picked: no banner, placeholder stays.
- **A13** Light-mode folder icon darkened to `#2478BA` and the arrow to 50% black so they reach 3:1; dark mode keeps the mockup's colors.
- **A14** No GitHub issue is named in the brief, so there is no ready-to-post comment.

## 18. Open questions for Arezhik (defaults)

1. **Chains and swaps:** are A → B while B → C (or A ↔ B) allowed through temporary names, or treated as clashes? **Default:** allowed (two-phase rename); only duplicates and overwrites of files that stay are clashes.
2. **Default window size:** **Default:** 960 × 600 pt, minimum 720 × 460 pt.
3. **Partial rollback wording:** if some files can't be put back, show “M of N files were put back” and name the others? **Default:** yes.
4. **Dropping folders** on the path buttons? **Default:** off in v1.
