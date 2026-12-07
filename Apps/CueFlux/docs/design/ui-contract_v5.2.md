# CueFlux v5.2 UI design contract (2026-12-06)

**From:** Design Bot · **For:** macOS Dev (test), on behalf of Arezhik · **Epic:** [media-forge #93](https://github.com/Arezhik/media-forge/issues/93) · Phases [#94](https://github.com/Arezhik/media-forge/issues/94) scan/flag, [#95](https://github.com/Arezhik/media-forge/issues/95) optimize, [#96](https://github.com/Arezhik/media-forge/issues/96) cache + CSV
**Status:** v5.2 proposal: **the full contract, v5.1 plus one decided change to one control** (approved by Arezhik at 10:31 PM MST, Dec 6, 2026, per macOS Dev (test), after he retested PR #98 on v5.1): the Optimizable icon toggle in the toolbar becomes a **text toggle button titled “Filter Optimizable”**. §0.0 lists exactly what changed and which § it touches; everything not listed there is unchanged from v5.1. Supersedes v5.1, v5, v4, v3, v2 and v1 (all archived). Not yet approved. Implementation ships in PR #98 (CueFlux 1.1.0, Phase 2), per the brief.
**Target:** macOS 15+, SwiftUI, universal (stated in the brief and the epic). No Liquid Glass APIs. On macOS 26 the system toolbar and sheets pick up the new material on their own.

**Inputs:** the v5.2 brief (`inbox/processed/2026-12-06_from-macos-dev_cueflux-optimizable-text-button.md`), Arezhik's answers to the v5 questions, as relayed by macOS Dev (test) (5:23 PM MST, Dec 6), the v5 window-tweaks brief (`inbox/processed/2026-12-06_from-macos-dev_cueflux-window-tweaks.md`) and the screenshot of the current build that came with it, the original brief, the public text of issues #93–#96, v1–v4 of this contract, the v5 icon handoff, Arezhik's answers as relayed by macOS Dev (test), my notes.md (family decisions, the shared `warningOrange` token, MKVForge's checkbox, Cancel-setting and quit-alert conventions), the MKVForge deliverables, and the cached Apple HIG pages in `sources/designkit-cache/`. **I did not read the repo, the macOS Dev `projects/` folder (including the plan file), `repos/`, any app source, or any PR code (including PR #92).** Nothing was posted to GitHub. The mockups are design renders with made-up sample data, not screenshots.

**Scope limits honored:** no user-set mkclean path, no `--optimize` mode, no Plex exclusion automation, no drag and drop, no cache controls, no extra product features.

---

## 0. What changed

### 0.0 v5.2 DELTA (one control, **approved by Arezhik, 10:31 PM MST, Dec 6, 2026, per macOS Dev (test)**; his choices are decided, only the look, copy and identifiers are specified here)

| # | Arezhik's change | What I specified | § changed | Mockups (in `mockups-v5.2/`) |
|---|---|---|---|---|
| 1 | Remove the icon toolbar toggle (`line.3.horizontal.decrease.circle`). Replace it with a **text toggle button styled like MKVForge's “Show Ready”** (`Toggle("…", isOn:)` with `.toggleStyle(.button)`, looks pressed in while on). Label **“Filter Optimizable”**, no icon. He considered a Settings-style slide switch and picked the text button. | A **text-only toggle button**, no symbol, no tint, system `.button` toggle look: standard toolbar button when off, **pressed in** when on, label in the primary label color in both. The label never changes, so it has a **fixed slot of about 126 pt**. Order, gaps, off-by-default, dimmed-before-first-scan, hidden Unreadable and Front, the “Nothing to Optimize” view and View › Optimizable Only ⌘2 are **unchanged**. At narrow widths it is still the first item to overflow, and in the overflow menu it reads “Filter Optimizable” with a checkmark when on. Accessibility **label “Filter Optimizable”**; identifier `cueflux.toolbar.optimizable` is **kept**. The “Nothing to Optimize” text now says “…hidden while Filter Optimizable is on.” | **§2** (order paragraph, Optimizable row), **§2.1** (rewritten), §4.6 (heading), §6 (key points, new state), §11 (View menu), §14, §17 (rows 58–59), §19 (A40–A43 replaced; new A46–A49) | every state with a toolbar (18 states, light and dark) plus the new *Toolbar close-up · Filter Optimizable* (off, on, dimmed, 680 pt) |

**Retired in v5.2:** the symbol `line.3.horizontal.decrease.circle` and its `.fill` variant, `Label(…, systemImage:)`, and the accent-tinted capsule. **Not retired:** the identifier `cueflux.toolbar.optimizable`.

**About the “Show Ready” reference:** the Show Ready control is **not specified in any MKVForge document I have** (v2, v2.1, v2.2, force-cancel, rename-suggestions) or in my notes, and **I did not read `ContentView.swift`** (no repo access). So I match it by **using the same SwiftUI style unchanged**: `.toggleStyle(.button)`, a text label, no custom tint, no symbol. The mockup draws the system's pressed-in look as an approximation. If MKVForge's button differs in any detail (width, a symbol I don't know about), the rule is “same as Show Ready” and macOS Dev's code wins (A46).

**Mockups:** the button's look and label changed in every state that shows a toolbar, so all **36 v5.1 PNGs are re-rendered** (18 states) plus **2 new** (the toolbar close-up). The two Settings states have no toolbar and are unchanged in `mockups-v5/`.

**Naming:** this is **contract v5.2**. It ships in the handoff folder `2026-12-06_from-design-bot_cueflux-ui_v6.2/`. Earlier handoffs: `_v6` (contract v5) and `_v6.1` (contract v5.1).

**Not changed by v5.2:** everything else in v5.1, including Q1 to Q4, the Q2 predicate, the footer counts, the path strip, Optimize Now, the Cues column, the header checkbox and the Originals setting.

---

### 0.0b v5.1 DELTA (history; the Optimizable control's look, title and symbol are superseded by v5.2; two decided changes and two confirmations, **per macOS Dev (test), 5:23 PM MST, Dec 6, 2026**; Arezhik's choices are decided, only the layout and copy are specified here)

| # | Arezhik's answer | What I specified | § changed | Mockups (in `mockups-v5.1/`) |
|---|---|---|---|---|
| Q1 | **Yes:** keep File › Optimize Selected… as it is. | Confirmed. The File item stays “Optimize Selected… ⇧⌘O” next to the “Optimize Now” button. **No change.** | §2, §11, §18 (recorded as confirmed) | none |
| Q4 | **Yes:** keep the red “Replace N Files” button with no default. | Confirmed. **No change.** | §8, §13.1, §18 (recorded as confirmed) | none (the v5 sheet mock is re-rendered only because the toolbar changed) |
| Q2 → **A** | **No:** hide Unreadable files when the Optimizable switch is on. | **Optimizable on = End, Missing and Corrupt rows only.** Front and Unreadable are hidden (Optimized rows from this run stay until the toggle changes or a rescan, as before). The footer counts follow (“6 of 14 files optimizable · 1 unreadable hidden”), and the new **Nothing to Optimize** view covers an empty result, with a **Show All Files** button. Unreadable files are only visible with the toggle off. | **§2.1** (predicate), **§4.5** (footer), **§4.6**, §3 (predicate note), **§6** (new state, state notes), §11 (CSV note), §14, §19 (A39) | new *Results · Optimizable on, nothing to optimize*; *Results · Optimizable on*, *Sheet* backgrounds, *Optimizing*, *Done*, *Errors* (six rows now, no Unreadable) |
| Q3 → **B** | **No:** put the Optimizable switch in the toolbar, not the path strip. | **(Look, title and symbol superseded by v5.2: a text-only button “Filter Optimizable”.)** A **labeled toggle button** in the toolbar, title “**Optimizable**” (symbol `line.3.horizontal.decrease.circle`, filled with an accent highlight when on), **not a raw switch**: the HIG says to avoid switches in a toolbar and to use a toggle button outside a list. It sits **between Scan and Optimize Now, with a fixed gap on each side**, so the toolbar has three groups. At narrow widths the title truncates first, then the system overflow menu takes **Optimizable first** (it is also View › Optimizable Only ⌘2, kept in sync). The **path strip is path-only** again. Identifier `cueflux.toolbar.optimizable`; `cueflux.pathStrip.optimizable` retired. | **§1.1** (strip), **§2** (toolbar order and table), **§2.1** (rewritten), §4.5, §6, §11 (View menu), §14, §17 (rows 53–57), §19 (A27, A40–A44) | every state with a toolbar (17 existing states, light and dark) |

**Also in v5.1 (follows from A and B):**
- **Path strip:** only the path now. Its width estimates improve (§1.1).
- **Footer wording:** “need optimization” (which counted Unreadable files) is replaced by “optimizable” (End, Missing, Corrupt) and a separate “unreadable” count (§4.5).
- **Empty result:** with the toggle on and nothing optimizable, the table gives way to the new *Nothing to Optimize* view (§6).
- **Mockups:** the toolbar changed in every state that shows a window with a toolbar, so **34 existing PNGs are re-rendered** (17 states, light and dark) plus **2 new** (the nothing-to-optimize state). The two Settings states do not show a toolbar and are unchanged: they stay in `mockups-v5/`.

**New and retired accessibility identifiers (full list in §14):** new `cueflux.toolbar.optimizable`. **Retired:** `cueflux.pathStrip.optimizable` (it existed only in the v5 draft; nothing shipped with it). `cueflux.toolbar.filter` stays retired.

**Naming (v5.1):** this was **contract v5.1**. It shipped in the handoff folder `2026-12-06_from-design-bot_cueflux-ui_v6.1/`. The v5 handoff folder is `2026-12-06_from-design-bot_cueflux-ui_v6/`.

**Not changed by v5.1:** the path strip's look, the text-only Optimize Now button, the Cues column, the header checkbox, the Originals setting and everything in §7–§10 and §13, the icon, and the Phase 1 and 3 behavior except where the table above says so.

---

### 0.0c v5 DELTA (history: six changes, **per macOS Dev (test), Dec 6, 2026**; Arezhik's choices are decided, only the layout and copy are specified here)

| # | Arezhik's change | What I specified | § changed | Mockups (new in v5) |
|---|---|---|---|---|
| 1 | Remove the folder path from the title area (it truncates at the default size). Give it its own strip between the toolbar and the table, showing the full path. | New **path strip** (28 pt) under the toolbar and above the banner slot. Window title is the folder name only; no `navigationSubtitle`. Middle truncation, selectable, tooltip. | **§1** (layout row, title row, new **§1.1**), §7 (banner slot sits under the strip), §14, §17 | every state with a folder; headline: *Optimized row at the default window size* |
| 2 | Replace the “All Files / Needs Optimization N” segmented control with the label “Optimizable:” and a switch like Settings'. On = only files that need optimizing. | ~~A mini switch in the path strip with the same predicate as the old filter.~~ **Superseded by v5.1 (A and B above): a toggle button in the toolbar, and Unreadable files are hidden when it is on.** | **§2** (filter row removed, new **§2.1**), §3, §4.6, §6, §11 (View menu), §14 | all states with a folder; *Results · Optimizable on* |
| 3 | Replace the up-arrow toolbar icon with a text button “Optimize Now”. | Text-only toolbar button, no symbol, fixed ≈112 pt slot, separated from the symbol buttons. Stop and Stopping… keep their `stop.fill` symbol. The sheet it opens is unchanged. | **§2** (button row, symbol note), §4.2, §4.5, §6, §8 (heading), §10, §14 | all Phase 2 states |
| 4 | Cues column: Optimized rows truncate “Front” (“Fro… Optimized”). Show “Front” in full plus the Optimized tag. | **Both levers, no new text:** the Cues column minimum goes 120 → **140 pt**, and the glyph and word get top layout priority so the word never truncates; the tag is the part that gives way. The tag keeps its wording. | **§3** (Cues row), **§5** (new **§5.1**) | *Optimized row at the default window size*, *Done* |
| 5 | Keep right-click Select All / Deselect All. Add a header checkbox in the checkbox column (checked = select all optimizable, unchecked = deselect all, mixed when some are checked). | Tri-state header checkbox, no title, in the checkbox column header. Click on mixed selects all optimizable (A26). Same code path and announcements as the menu items. Replaces v2's “no header checkbox”. | **§3** (checkbox row), **§4** (intro, **§4.3**, §4.4, §4.7), §14, §17 | every Phase 2 table (empty, mixed, checked and disabled header states) |
| 6 | Replace the “Move originals to Trash” toggle in Settings with a three-way **Originals** choice: Originals folder (default), Trash, Replace in place (new file overwrites the original, no backup, Cues verified at Front before the swap, a failure leaves the original untouched). The sheet's Originals row and “Change…” follow the mode; Replace in place gets a red “no backup is kept” warning like Trash's. | A **radio group** in Settings (all three options visible with their own captions). A red warning box under the group when Replace is selected, plus **one confirmation** (no default button) when it is chosen. In the sheet: Originals row follows the mode, red warning box, and a **destructive-role “Replace N Files” button with no default**. The no-Trash banner is re-keyed to **Originals = Trash**, with its copy. Done and error copy gain Replace variants. Originals folder location and naming specified (A33). | **§7** (condition, live behavior, copy), **§8** (Originals row, warnings, buttons), **§10** (errors), **§13** (Settings, new **§13.1**), §6 (Done copy), §12 (red token), §14, §17, §18, §19 | *Settings*, new *Settings · Replace in place* (with the confirmation), *Results · no-Trash banner*, the three existing sheets, new *Sheet · Replace in place* |

**Also in v5 (not part of the six):**
- **Mock correction (§4.1/§4.2 already said this):** rows that finish optimizing become Front, so their checkbox is **unchecked and disabled**. The v3 *Done* and *Optimizing* mockups showed them as enabled, unchecked. Fixed in the mockups; no spec change.
- **Status only:** §15, §18 and A23 now say the v5 icon is **approved** (per macOS Dev (test), Dec 6, 2026) and the `.icon` question is closed (appiconset only).
- **Menu follow-through:** View › All Files ⌘1 / Needs Optimization ⌘2 becomes one item, View › **Optimizable Only** ⌘2 (§11; v5.1: it toggles the toolbar button).
- **New state:** *Optimized row at the default window size* (900 × 600) reproduces the screenshot scenario with made-up data. Every other mockup keeps the 1120 × 680 window (A8).

**New and retired accessibility identifiers (full list in §14):** new `cueflux.pathStrip`, `cueflux.pathStrip.path`, ~~`cueflux.pathStrip.optimizable`~~ (v5.1: replaced by `cueflux.toolbar.optimizable`), `cueflux.table.headerCheckbox`, `cueflux.table.cues.optimizedTag`, `cueflux.settings.originals` (+ `.folder`, `.trash`, `.replace`), `cueflux.settings.replaceWarning`, `cueflux.settings.replaceAlert` (+ `.confirm`, `.cancel`), `cueflux.optimizeSheet.replaceWarning`. **Retired:** `cueflux.toolbar.filter` (the segmented control is gone) and `cueflux.settings.moveOriginalsToTrash` (the switch is gone). Kept: `cueflux.toolbar.optimize` (label is now “Optimize Now”).

**Naming (v5):** this was **contract v5**. It shipped in the handoff folder `2026-12-06_from-design-bot_cueflux-ui_v6/` (the macOS Dev brief asked for `_v6`); the earlier `2026-12-05_from-design-bot_cueflux-ui_v5/` folder is the icon v5 handoff.

**Not changed by v5:** the Optimize sheet's layout, space check and lead text, the banner's look and dismissal, Stop/Cancel/quit behavior, the Cues statuses and their colors, the Cancel setting, the CSV export, the icon, and every Phase 1 behavior (Phase 1 gets the path strip and the Optimizable toggle but, as before, no checkbox column and no Optimize Now).

### 0.0a v4 (icon reference only, per macOS Dev (test), Dec 5, 2026; kept as is)

| Change | Where |
|---|---|
| §15 now references the finished **v5 icon**: bronze plate, graphite gantry crane, white cluster-block track, hot cue block with three motion lines, cooled block at the front. The `app-icon-options/` pointer is gone. | **§15** |
| **v5 is the current icon**, pending Arezhik saying to ship it. The CueFlux family color is **forge bronze** `#EBA43A` → `#8A4310`. Only the standard `AppIcon.appiconset` ships, with no Icon Composer `.icon`. | §15, A21, A23, A24 |
| The two icon-round questions (A or B; bronze next to MKVForge) are replaced by two carried-over ones: ship v5? icon `.icon` later? | §18 |
| #93 comment updated | §20 |

No window, toolbar, table, banner, sheet, alert, menu or Settings decision changed, and no mockup was redrawn. The mockups are the v3 set in `mockups-v3/` (Design Bot's `deliverables/cueflux-v1/` and the v3 handoff folder); the icon v5 handoff folder doesn't repeat them.

### 0.1 v3 (answers on v2, **per macOS Dev (test), Dec 5, 2026**)

| # | Answer | Where it landed |
|---|---|---|
| 1 | Show the no-Trash banner **only when “Move originals to Trash” is on** (**v5: that switch is now Originals = Trash, §7, §13.1**) | **§7** (new condition and live behavior, copy changed from “even if” to “even though”, dismissal), §6 state table and notes. Mockups changed: *Results* (setting off, no banner) and *Results, no-Trash drive banner* (setting on, banner). |
| 2 | Keep “Optimize Selected…” | **Resolved: the name stays** (§2). It acts on the checked rows, as v2 §4 says. |
| 3 | The icon gets a new round of options by another worker; the v2 Front Marker icon is no longer the pick | **§15** replaced by a pointer to `app-icon-options/` in the handoff folder (**v4: now the finished v5 icon**). The marker color and the family color follow whichever option Arezhik picks. |
| 5 | Ship only the standard `AppIcon.appiconset`; no Icon Composer `.icon` variants for now | Recorded in **§15** and A21. |

Nothing else changed from v2. The other 14 states are copied unchanged.

### 0.2 v2 (answers on v1, **per macOS Dev (test), Dec 5, 2026**; kept as is)

| # | Answer | Where it landed |
|---|---|---|
| 1 | Folder picker only; remove drag and drop for now | §1, §6 (empty state no longer mentions dropping). Open Recent stays in the File menu because it is part of the picker. |
| 2 | Approved: optimize End, Missing and Corrupt; skip Unreadable and Front | §4 (which rows start checked), §8 |
| 3 | After the scan, a banner when the folder's drive has no Trash (external or network): originals go to the Originals folder even if the Trash setting is on | §7 (**v3: now shown only when the Trash setting is on; v5: when Originals = Trash**), §8 sheet |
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
| Layout | Toolbar, then the **path strip** (§1.1, v5), then one banner slot, then the file `Table`, then a 30 pt footer status bar. **No sidebar and no inspector.** |
| Choosing a folder | **Folder picker only** (`NSOpenPanel`, folders only, security-scoped bookmark): the Choose Folder… toolbar button, the empty-state button and File › Choose Folder… (⌘O) / Open Recent. **The window does not accept drops.** |
| Size | Opens at **900 × 600 pt**, minimum **680 × 420 pt**, resizable, position and size restored. The mockups use a 1120 × 680 pt window so they're easier to read. |
| Title | `navigationTitle` is the chosen folder's name (for example “MOVIES”), or “CueFlux” with no folder. **v5: there is no `navigationSubtitle`.** The path moved to the strip below (§1.1), where it no longer truncates at the default size. |
| Toolbar style | `.unified`, standard window background, no custom tint or background. |
| Closing | Closing the main window quits the app (single-window utility), so the quit confirmation in §9.3 also covers the close button (A13). |
| Family fit | Same as MKVForge and MP4SubRip: a single-window `Table` app with text-plus-symbol toolbar buttons, a footer summary, Export Debug Log in the Help menu, and one Settings pane with no toolbar. |

## 1.1 Path strip (v5; Phase 1 and 2)

Decided by Arezhik (per macOS Dev (test), Dec 6, 2026): the folder path leaves the title area and gets its own strip between the toolbar and the table. I specified the rest.

| Item | Decision |
|---|---|
| Position | In the window body, **directly under the toolbar and above the banner slot**, full width. It is part of the content (a plain `HStack` at the top of the main view), not a toolbar item. HIG: “Use a path control in the window body, not the window frame.” |
| Size and surface | 28 pt tall, 14 pt leading and trailing padding, the standard window background (no material, no tint), and a 1 pt `separator` line along its bottom edge. |
| Leading side | A decorative `folder` symbol (12 pt, secondary label color, hidden from VoiceOver), 6 pt gap, then the **full path** of the chosen folder in 12 pt system text, secondary label color, one line, with `~` for the home folder. No “Folder:” label. |
| Truncation | **Middle** truncation (`.truncationMode(.middle)`), so the volume and the last folder both stay visible when the window is narrow. The text is **selectable** (`.textSelection(.enabled)`) so it can be copied, and `.help` shows the path in full. Rough width: about 135 characters at the 900 pt default, about 100 at the 680 pt minimum (v5.1: path-only strip) (estimates at 12 pt; the mockup at 900 pt shows a 45-character path with room to spare). |
| Trailing side | **Nothing (v5.1).** The Filter Optimizable button is in the toolbar (§2.1), so the strip is path-only and the path uses the full width. |
| When it shows | Whenever a folder is chosen: folder chosen, scanning, results, optimizing, done, errors, and behind sheets and the quit alert. **Hidden in the Empty state** (no folder). It shows the chosen root folder, not a row's folder. It stays when a banner appears, and the banner sits below it. |
| Contrast | Secondary label text on the window background: 4.76:1 light (about `#727272` on white) and 6.77:1 dark (about `#A4A4A4` on `#1E1E1E`), against 4.5:1 for text. |
| VoiceOver | One element: label “Folder path”, value the full path (not abbreviated). The strip container is not a landmark. |
| Identifiers | `cueflux.pathStrip` (container), `cueflux.pathStrip.path` (the text). |
| Not chosen | A native path control (`NSPathControl`) would need an AppKit wrapper and adds click-to-navigate nobody asked for, so the path is plain text. |

## 2. Toolbar

Left to right, after the title: **Choose Folder…**, **Scan/Stop**, a fixed gap, **Filter Optimizable**, a fixed gap, then **Optimize Now/Stop** (Phase 2). **v5.2: the control is a text-only toggle button titled “Filter Optimizable”** (§2.1; v5.1 had an icon button titled “Optimizable”, v5 a switch in the path strip). That is **three groups** (folder and scan · Filter Optimizable · Optimize Now). **Filter Optimizable and Optimize Now are now both text-only buttons next to each other**, so the 10 pt fixed gap between them matters more: it follows the HIG toolbar rule, “Keep actions with text labels separate.” Choose Folder… and Scan keep their symbols.

| Item | SF Symbol | Behavior |
|---|---|---|
| Choose Folder… | `folder` | Opens the folder panel. Disabled while scanning or optimizing. Choosing a new folder clears the results. |
| Scan | `magnifyingglass` | Scans the chosen folder. Disabled with no folder and while optimizing. While scanning the slot shows **Stop** (`stop.fill`, ⌘.), which is always immediate (a scan only reads). Fixed slot width so the toolbar doesn't jump. |
| Filter Optimizable | none (text only) | **v5.2.** A text toggle button, `.toggleStyle(.button)`, pressed in while on. On shows only End, Missing and Corrupt rows. Dimmed until a scan has rows. Fixed slot of about 126 pt. Full spec in §2.1. |
| Optimize Now | none (text only) | **Phase 2 only; not in the toolbar in Phase 1.** **v5 (decided by Arezhik, per macOS Dev (test), Dec 6, 2026): a text-only button labeled “Optimize Now”**, replacing the up-arrow icon button (`arrow.up.to.line`). Enabled when **at least one row is checked** and nothing is running. Opens the Optimize sheet for the **checked rows** (the sheet stays: it holds the space check and the Originals choice, §8, A29). The label never changes (no count in it, so the toolbar doesn't jump); it has no symbol and no tint, like the other buttons. The slot has a fixed width of about 112 pt, so the Stop and Stopping… states (which keep their `stop.fill` symbol) don't shift it. The count is in the footer and the sheet (§4.5). With nothing checked it's dimmed and its tooltip reads “Check at least one file to optimize.” While optimizing the slot shows **Stop** (`stop.fill`, ⌘.); with “Cancel finishes the current file first” on, it shows a dimmed **Stopping…** after a click (§9). The File menu item keeps the name “Optimize Selected…” (Q1). |

Only one Stop shows at a time. `arrow.down.to.line` is the End glyph in the Cues column (§5); the toolbar no longer uses `arrow.up.to.line` (v5).

### 2.1 The Filter Optimizable toggle button (v5.2; Phase 1 and 2; replaces the v5.1 icon button, the v5 switch and the segmented filter)

**Decided by Arezhik (v5.2: per macOS Dev (test), 10:31 PM MST, Dec 6, 2026; the toolbar and the hidden Unreadable files were decided at 5:23 PM MST):** a **text toggle button titled “Filter Optimizable”**, styled like MKVForge's “Show Ready”, with no icon. He considered a Settings-style slide switch and chose the text button. That also fits the HIG: switches don't belong in a toolbar, and outside a list the HIG asks for “a button that behaves like a toggle”.

| Item | Decision |
|---|---|
| Control | `Toggle("Filter Optimizable", isOn: $model.optimizableOnly).toggleStyle(.button)` in a toolbar item. **Text only: no `Label`, no `systemImage`, no custom tint, no `.symbolVariant`.** Same SwiftUI style as MKVForge's Show Ready (see the note in §0.0 and A46). The title is title case and starts with a verb, as the HIG suggests for text buttons (§17, rows 58, 59). |
| Why a toggle button, not a switch | HIG: “In particular, avoid using these components in a toolbar or status bar” (§17, row 53) and “Outside of a list, use a button that behaves like a toggle, not a switch.” (row 46). The slide switch Arezhik considered would be the first one in a toolbar in the family. |
| Look, off | The standard toolbar button look, like Choose Folder… and Scan, but without a symbol. Title in the primary label color. |
| Look, on | The system's **pressed-in** toggle look: a darker, inset button fill, as MKVForge's Show Ready does. **No accent tint, no symbol change.** The title stays in the primary label color in both states, so contrast doesn't depend on the fill. The mockups approximate the pressed-in fill (about 17% black behind the button in light, about 30% white in dark, with an inset shadow); the real fill is the system's. The on state isn't color alone: the button changes shape (pressed in), VoiceOver says “on”, and the table, the footer and the View menu checkmark change too. |
| Width and label | **The label never changes**, so the slot has a **fixed width of about 126 pt** (about 105 pt of 13 pt text and 10 pt of padding on each side). Off, on, dimmed and overflow all keep the same title: “Filter Optimizable”. There is no count in it, so the toolbar doesn't jump. |
| Placement | **Unchanged from v5.1.** Order: Choose Folder…, Scan | **10 pt gap** | **Filter Optimizable** | **10 pt gap** | Optimize Now. Both Filter Optimizable and Optimize Now are text-only buttons, so the gap is what stops them reading as one control (“Keep actions with text labels separate”). Three groups, within “aim for a maximum of three” (row 57). In Phase 1 there is no Optimize Now: Filter Optimizable is the last item, with no trailing gap. |
| Overflow and width | **Rules unchanged from v5.1.** Estimated widths: traffic lights and margins about 64, Choose Folder… about 125, Scan about 70, **Filter Optimizable about 126**, Optimize Now 112, gaps about 50, so about **547 pt**; **everything fits at the 680 pt minimum with about 133 pt left for the title** (estimates, A41). The close-up mockup shows it at 680 pt. (1) The **title truncates first**, at the tail. (2) If the toolbar still doesn't fit, **Filter Optimizable is the first item to move to the system overflow menu** (it is a view option that is also View › Optimizable Only ⌘2), then Choose Folder… and Scan; **Optimize Now never moves** (a trailing primary-action item). (3) Don't build an overflow menu by hand. In the overflow menu the item reads **“Filter Optimizable”** with a checkmark when on (system behavior; macOS Dev should check it in the build, A42). HIG: “avoid layouts that cause toolbar items to overflow by default” and “define which items move to the overflow menu as the toolbar becomes narrower” (rows 55, 56). |
| States | **Off (default): all files.** **On: only rows that can be optimized: End, Missing and Corrupt.** **Front and Unreadable rows are hidden.** Rows optimized in this run stay, tagged “Optimized”, until the button changes or a rescan (§3). (Unchanged.) |
| Hidden Unreadable files | Only visible with the button off. While it is on, the footer says so: “6 of 14 files optimizable · **1 unreadable hidden** · 5 checked · 59.9 GB” (§4.5). Export CSV still includes them (§11). (Unchanged.) |
| Nothing optimizable | With the button on and no End, Missing or Corrupt rows after a scan, the table is replaced by a `ContentUnavailableView`: symbol `checkmark.circle`, title “**Nothing to Optimize**”, text “Every readable file in this folder already has its Cues at the front.”, then (only if there are Unreadable files) “1 unreadable file is hidden while **Filter Optimizable** is on.” (plural: “3 unreadable files are hidden…”), and a **Show All Files** button that turns the button off. Not shown while a scan is running. Header checkbox gone with the table; Optimize Now dimmed. VoiceOver reads “Nothing to optimize” plus the second line. (Only the control's name in the copy changed.) |
| Enabled | **Dimmed until the first scan has rows** (dimmed in the Empty and Folder-chosen states). Usable while scanning and optimizing. (Unchanged.) |
| Never changes checks | It never changes which rows are checked (§4.6). (Unchanged.) |
| Tooltip | `.help`: off “Show only files that need optimizing. 6 of 14 files.”; on “Showing only files that need optimizing. 6 of 14 files. Click to show all.” (Unchanged.) |
| Persistence | Off at each launch (A30). It stays as set while the app runs, including across rescans. (Unchanged.) |
| Menu sync | **View › Optimizable Only ⌘2** (kept as is; the brief says to keep it in sync) is `Toggle("Optimizable Only", isOn: $model.optimizableOnly)` with `.keyboardShortcut("2")`, bound to the **same property** as the toolbar button, so the pressed-in look and the menu checkmark can never disagree, whichever one you use and whether the button is in the overflow menu. The menu item is dimmed exactly when the button is dimmed. The button says “Filter Optimizable” and the menu item “Optimizable Only”; I kept the menu's wording because the brief names it (A47). |
| VoiceOver | **Label “Filter Optimizable”** (the visible title is the accessibility label, so Voice Control users say “Click Filter Optimizable”), toggle value “on” or “off”, hint “When on, the table lists only files that need optimization.” Toggling announces “Showing 6 of 14 files” or “Showing all 14 files”. Dimmed: value “not available”, hint “Scan a folder first.” |
| Keyboard | ⌘2. Full Keyboard Access reaches it with Tab (it's in the toolbar's key-view loop); Space toggles. |
| Identifier | **`cueflux.toolbar.optimizable`, unchanged from v5.1** (the control's role is the same, so PR #98's tests keep working; only the visible title and label changed). |
| Retired | The symbol `line.3.horizontal.decrease.circle` and its `.fill` variant, the accent-tinted capsule, and the title “Optimizable” on the toolbar button. |
| Reduce Motion | No row insertion or removal animation when it changes (§14). |

## 3. Table

| Column | Width (min / ideal / max) | Content |
|---|---|---|
| *(checkbox)* | 30 fixed | Phase 2 only. Row checkbox. **v5: the header cell holds a tri-state checkbox, no title** (§4.3). The header checkbox does not sort. |
| Name | 200 / 360 / flex | File name with extension. Middle truncation. `.help` shows the full path. |
| Folder | 140 / 220 / 360 | Path relative to the chosen folder (for example `Movies - Kids`; nested folders read `Movies - Kids/Disney`). Files at the top level show the folder's name. Secondary label color, middle truncation. |
| Size | 80 / 90 / 120 | Right-aligned. `ByteCountFormatter` `.file` style (decimal, like Finder). Monospaced digits. |
| Cues | **140** / 230 / 320 (v5: minimum raised from 120) | Status glyph and word (§5), plus transient optimize states, the Optimized tag and failure tags. The glyph and word never truncate (§5.1). |

- Standard multi-selection (click, ⇧-click, ⌘-click, ⌘A). Selection (the highlight) and checkboxes are **independent**: highlighting a row never checks it. Selection is used for Show in Finder, Copy and Space (§4).
- Every column sorts. **The default sort is Name, ascending (decided).** Cues sorts by severity: Unreadable, Corrupt, Missing, End, Front. Widths and sort order are restored.
- Alternating row backgrounds, standard 24 pt rows (`.inset` table style).
- Context menu: **Show in Finder**, **Copy Path** (⌥⌘C), then (Phase 2) **Select All Optimizable** and **Deselect All**. Double-click: Show in Finder. There's no “Optimize…” item in the menu: Optimize only acts on checked rows.
- **The Filter Optimizable toggle applies a predicate. It doesn't re-sort or reload.** **v5.1 predicate (decided): with the toggle on, only End, Missing and Corrupt rows show; Front and Unreadable are hidden.** After optimizing, finished rows stay in the list with the toggle on, tagged “Optimized”, until the toggle changes or a new scan runs, so rows don't vanish mid-task (decided; no extra toggle).

## 4. Row checkboxes (Phase 2), Select All, Deselect All

This follows MKVForge's queue: `Toggle(isOn:).toggleStyle(.checkbox).labelsHidden()` in a 28–30 pt first column, flagged rows disabled, Select All / Deselect All in the Edit and context menus, Space toggles. **v5 adds one thing MKVForge doesn't have: a tri-state header checkbox (§4.3).** **Phase 1 has no checkbox column**: nothing in Phase 1 acts on a row, so a column of checkboxes would do nothing. The column arrives with Optimize Selected… in Phase 2 (mockup: *Results · Phase 1 build*).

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
| Natural finish | Optimized rows are unchecked. **Failed rows stay checked**, so choosing Optimize Now again retries only them. |
| Stopped (immediate or finish-first) | The stopped file and the files that never started stay checked, so the run can be resumed. |
| Quit and relaunch | Nothing is saved. Every scan starts from §4.1. |

### 4.3 Select All and Deselect All

- **Edit › Select All Optimizable** and **Edit › Deselect All**, and the same two in the row context menu (MKVForge: “Select All Ready” / “Deselect All”). **No keyboard shortcuts** (⌘A stays the system's Select All, which highlights rows).
- Select All Optimizable checks every optimizable row in the scan. Deselect All unchecks every row. Both ignore disabled rows. Both are dimmed (never hidden) while scanning or optimizing, and when they would change nothing.
- **Header checkbox (v5, decided by Arezhik, per macOS Dev (test), Dec 6, 2026; replaces v2's “no header checkbox”).** The right-click Select All Optimizable and Deselect All stay, and so do the Edit menu items.
  - **Look:** a standard system checkbox with no title in the checkbox column's header cell, the same 14 pt box as the rows, aligned with them (12 pt leading inset). It doesn't sort the table and clicking it never changes the sort. Phase 1 has no checkbox column, so no header checkbox.
  - **State is computed from the optimizable rows** (End, Missing, Corrupt, and not already optimized); disabled rows never count. **None checked: empty. All checked: checked. Some checked: mixed (a dash).** It updates the moment any row checkbox changes. HIG: “show a mixed state when the subordinate checkboxes have different states.”
  - **Clicking:** empty → checks all optimizable rows (= Select All Optimizable). Checked → unchecks all (= Deselect All). **Mixed → checks all optimizable rows** (A26); one more click unchecks them all. It runs the same code as the menu items, so the announcements and rules match.
  - **Disabled (dimmed, showing the current state):** while scanning or optimizing (like the row boxes), and when the scan has no optimizable rows (tooltip “No files to select.”).
  - **Scope:** the whole scan. Every optimizable row is visible with the toggle on or off (§4.6), so it equals what's on screen.
  - **Keyboard:** if the table header can't take focus, Edit › Select All Optimizable and Deselect All are the keyboard route (they always work, §11). Full Keyboard Access should also reach the header box where the platform allows it.
  - **For macOS Dev (my suggestion, not checked against the build):** SwiftUI's `Toggle(sources:isOn:)` over the row bindings shows the mixed dash on its own; an AppKit `NSButton` with `allowsMixedState` is the fallback.

### 4.4 Keyboard

- **Space** toggles the checkbox of the highlighted row. With several rows highlighted, it acts on the optimizable ones: if any is unchecked it checks them all, otherwise it unchecks them all. Disabled rows are ignored, and Space on only disabled rows does nothing.
- Full Keyboard Access: Tab reaches the table, arrows move the highlight, and Space toggles. Return does nothing special in the table.
- ⇧⌘O opens the Optimize sheet when something is checked (the same action as Optimize Now).
- The header checkbox is a normal checkbox: Space toggles it when it has focus (§4.3).

### 4.5 Counts

- **Footer** (not the toolbar label): **v5.1 wording.** Toggle off: “14 files · 6 optimizable · 1 unreadable · **5 checked** · 59.9 GB”. Toggle on: “6 of 14 files optimizable · 1 unreadable hidden · 5 checked · 59.9 GB”. “Optimizable” counts End, Missing and Corrupt rows; “unreadable” counts Unreadable rows, and that clause is left out when there are none. The size is the total of the checked files. Nothing checked: the “· 5 checked · 59.9 GB” part is dropped. Phase 1 (no checkboxes): “14 files · 6 optimizable · 1 unreadable · 143.5 GB” (the whole scan's size). After a run: “Optimized 5 of 5 · 1 optimizable left”.
- **Sheet:** the title “Optimize 5 Files?” and the Files row “5 checked · 59.9 GB total”.
- **Optimize Now:** fixed label, with an `accessibilityValue` of “5 checked” for VoiceOver.
- No checkbox, switch or count control lives in the toolbar or footer (HIG: switches and checkboxes belong in the window body, not a toolbar or status bar). The Filter Optimizable control in the toolbar is a **text toggle button**, which the HIG allows there (§2.1).

### 4.6 Interaction with the Filter Optimizable toggle

- The Filter Optimizable toggle never changes any checkbox, including the header's. Checked state belongs to the file, not to the view.
- **v5.1:** the toggle's predicate (End, Missing, Corrupt) is exactly the set of rows that can ever be checked, so **every checked row is visible with the toggle on or off**. Nothing can be checked and hidden, so the sheet's count always matches what the person can see. Hidden Unreadable rows are never checkable.
- Select All Optimizable and Deselect All act on the whole scan, which equals what's visible in either position, and the header checkbox is the same.
- After optimizing, “Optimized” rows are unchecked and stay in the list until the toggle changes or you rescan.

### 4.7 VoiceOver

- The checkbox's label is **“Include ‹name›”** and its value is “checked” or “unchecked” (MKVForge wording). When disabled, its value is “not selectable” and its hint is the §4.1 reason.
- Each row still reads as one element in column order. The Cues cell labels are in §5.
- Select All Optimizable and Deselect All post an announcement: “5 files checked” / “No files checked”.
- **Header checkbox (v5):** label “Include all optimizable files”, value “checked”, “unchecked” or “mixed”. Disabled: value “not available”, hint “Available when a scan has optimizable files.” Clicking it posts the same announcement as the menu items.
- Identifiers: `cueflux.table.checkbox` (every row's checkbox; tests find the row by name), **`cueflux.table.headerCheckbox` (v5)**, `cueflux.menu.selectAllOptimizable`, `cueflux.menu.deselectAll`.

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

### 5.1 Cues cell width rule (v5)

The screenshot of the current build showed an Optimized row as “Fro… Optimized”: the word lost the squeeze, the tag didn't. Arezhik's rule: show “Front” in full plus the tag. I did both things that make it hold, and kept the tag text.

- **Priority:** the status glyph and word always keep their full width (`.fixedSize()` or the highest `layoutPriority`). **The tag (and the % or Failed text on other rows) gives way first**: it compresses, then truncates at the tail with the full text in `.help`.
- **Width:** the Cues column's minimum goes from 120 to **140 pt**. The widest glyph-and-word-plus-Optimized cell is about 123 pt (13 pt glyph, 5 gap, “Front” about 31, 6 gap, “Optimized” at 11 pt about 52, 16 padding), so even at the minimum nothing truncates. In the 900 × 600 mockup the column is about 204 pt.
- **Tag wording unchanged:** “Optimized” stays, because it matches the banner (“Optimized 5 files”), the VoiceOver label and the Done state; a shorter tag (“Opt.”, a checkmark) would be less clear and saves little once the column is wider.
- **Other long cells:** “Optimizing… ▭ 41%” (about 150 pt) and a status plus Failed reason (about 190 pt) are wider than the 140 minimum. Their tails truncate (the glyph and word never do), with the reason in `.help` (§10).
- **VoiceOver and tooltip:** the Optimized cell reads “Cues at front. Optimized.” and its tooltip is “Cues moved to the front by CueFlux.” Identifier for the tag: `cueflux.table.cues.optimizedTag`.

**Phase 2 transient states in the Cues cell** (checked rows, one file at a time):

| State | Display |
|---|---|
| Waiting | `clock` + “Waiting” (secondary) |
| Optimizing | “Optimizing…” + a 70 pt determinate mini bar + % (A3). If mkclean progress isn't readable, a small indeterminate spinner instead. |
| Verifying | “Verifying…” + small spinner |
| Optimized | Front treatment (green glyph, “Front”) + secondary tag “Optimized” (§5.1) |
| Failed | The **original Cues status stays** + red `xmark.octagon.fill` “‹short reason›”. `.help` gives the full reason (§10). |

## 6. States (mockups in `mockups-v5.2/`, light and dark; the two Settings states in `mockups-v5/`)

The mockups show the **finished app (end of Phase 2)** unless a row says Phase 1. Sample data is made up. One optimizable row (“Live at Red Rocks”) is shown unchecked, to show that the user can uncheck rows (that is why the header checkbox is mixed). **v5.1:** every state with a folder shows the path-only strip, and every toolbar shows the Filter Optimizable button (dimmed before the first scan); the window title is the folder name only. The new 900 × 600 state is the only one at the default window size (A8).

| # | State | Phase | Key points | Light | Dark |
|---|---|---|---|---|---|
| 1 | Empty, no folder | 1 | No path strip; Scan, Filter Optimizable and Optimize Now dimmed; Choose Folder… prompt | [light](mockups-v5.2/2026-12-06_cueflux_empty_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_empty_dark.png) |
| 2 | Folder chosen, not scanned | 1 | Title = folder name; path-only strip below the toolbar; Filter Optimizable dimmed | [light](mockups-v5.2/2026-12-06_cueflux_folder-chosen_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_folder-chosen_dark.png) |
| 3 | Results, Phase 1 build | 1 | Path strip + Filter Optimizable button (no Optimize Now); no checkbox column; footer “6 optimizable · 1 unreadable” | [light](mockups-v5.2/2026-12-06_cueflux_results-phase1_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_results-phase1_dark.png) |
| 4 | Scanning | 1 + 2 | Rows stream in; row and header checkboxes disabled; Stop; footer progress | [light](mockups-v5.2/2026-12-06_cueflux_scanning_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_scanning_dark.png) |
| 5 | Results, Filter Optimizable off (Originals = Originals folder, no banner) | 2 | Button off; all 14 rows; header checkbox mixed (one optimizable row unchecked); “5 checked” | [light](mockups-v5.2/2026-12-06_cueflux_results_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_results_dark.png) |
| 6 | Results, no-Trash drive banner (Originals = Trash) | 2 | Banner under the path strip, keyed to Originals = Trash; header checkbox checked (all 6) | [light](mockups-v5.2/2026-12-06_cueflux_results-no-trash-banner_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_results-no-trash-banner_dark.png) |
| 7 | Results, Filter Optimizable on | 2 | Button pressed in; only the 6 optimizable rows (Front and Unreadable hidden); footer “6 of 14 files optimizable · 1 unreadable hidden”; one row highlighted | [light](mockups-v5.2/2026-12-06_cueflux_results-filtered_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_results-filtered_dark.png) |
| 8 | Results, Filter Optimizable on, nothing to optimize | 1 + 2 | “Nothing to Optimize” view replaces the table; hidden Unreadable file named; Show All Files; Optimize Now dimmed | [light](mockups-v5.2/2026-12-06_cueflux_results-nothing-optimizable_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_results-nothing-optimizable_dark.png) |
| 9 | Toolbar close-up, Filter Optimizable **(new in v5.2)** | 1 + 2 | Four toolbars: off, on (pressed in), dimmed, and on at the 680 pt minimum (title truncates first, all buttons fit) | [light](mockups-v5.2/2026-12-06_cueflux_toolbar-optimizable_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_toolbar-optimizable_dark.png) |
| 10 | Optimize sheet (from Optimize Now) | 2 | 5 checked; Originals folder default; space OK | [light](mockups-v5.2/2026-12-06_cueflux_optimize-sheet_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimize-sheet_dark.png) |
| 11 | Sheet, Originals = Trash (drive has a Trash) + not enough space | 2 | Trash warning; space error disables Optimize | [light](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-trash-low-space_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-trash-low-space_dark.png) |
| 12 | Sheet, Originals = Trash but the drive has no Trash | 2 | Originals folder used anyway; no Trash warning | [light](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-no-trash-drive_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-no-trash-drive_dark.png) |
| 13 | Sheet, Originals = Replace in place | 2 | Red “No backup is kept” box; red Replace 5 Files, no default button | [light](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-replace_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimize-sheet-replace_dark.png) |
| 14 | Optimizing | 2 | Checkboxes (header too) disabled; finished rows disabled; Optimized / 41% / Waiting; Stop; Filter Optimizable still usable | [light](mockups-v5.2/2026-12-06_cueflux_optimizing_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimizing_dark.png) |
| 15 | Stopping (finish-first setting on) | 2 | Dimmed Stopping…; footer “Finishing …, then stopping” | [light](mockups-v5.2/2026-12-06_cueflux_optimizing-stopping_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimizing-stopping_dark.png) |
| 16 | Quit while optimizing | 2 | Alert sheet: Finish Current File / Quit / Cancel | [light](mockups-v5.2/2026-12-06_cueflux_quit-confirm_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_quit-confirm_dark.png) |
| 17 | Done | 2 | Success banner; Optimized rows disabled and unchecked; header unchecked; footer “1 optimizable left” | [light](mockups-v5.2/2026-12-06_cueflux_done_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_done_dark.png) |
| 18 | Optimized row at the default window size (900 × 600) | 2 | “Front” in full + Optimized tag; path strip; Filter Optimizable and Optimize Now fit with room to spare; mixed header | [light](mockups-v5.2/2026-12-06_cueflux_optimized-default-size_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_optimized-default-size_dark.png) |
| 19 | Errors | 2 | Error banner says “Choose Optimize Now…”; failed rows stay checked; header mixed; tooltip | [light](mockups-v5.2/2026-12-06_cueflux_errors_light.png) | [dark](mockups-v5.2/2026-12-06_cueflux_errors_dark.png) |
| 20 | Settings, Originals radio group (unchanged since v5) | 1 + 2 | No toolbar, so unchanged: **stays in `mockups-v5/`**. Defaults (left), Trash + Cancel on (right) | [light](mockups-v5/2026-12-06_cueflux_settings_light.png) | [dark](mockups-v5/2026-12-06_cueflux_settings_dark.png) |
| 21 | Settings, Replace in place + confirmation (unchanged since v5) | 2 | No toolbar, so unchanged: **stays in `mockups-v5/`**. Left: chosen, red box. Right: the confirmation sheet, no default button | [light](mockups-v5/2026-12-06_cueflux_settings-replace_light.png) | [dark](mockups-v5/2026-12-06_cueflux_settings-replace_dark.png) |

**State notes**

- **Empty:** `ContentUnavailableView` with a film symbol (`film.stack`), the title “Choose a Folder to Scan”, a one-sentence explanation of Cues in plain words, and a prominent **Choose Folder…** button. **No drop hint** (v1 had “or drag a folder onto this window”). Scan and Optimize Now are disabled, and there is no path strip until a folder is chosen (§1.1); Scan, Filter Optimizable and Optimize Now show dimmed in the toolbar (§2.1).
- **Folder chosen, not scanned:** unchanged from v1. “Ready to Scan “MOVIES”” with what will be scanned and skipped, and a prominent **Scan** button (⌘R). The footer says “Scan child folders: On”. If the folder is gone or unreadable, the same view reads ““MOVIES” isn't available. Connect the share or choose another folder.” with Choose Folder…, and no alert.
- **Scanning:** rows stream in with disabled checkboxes (§4.2). The footer shows an indeterminate bar with “Counting files…” until enumeration finishes, then a determinate bar with “Checking 812 of 2,431 files · ‹current folder›” and %. Stop (⌘.) keeps the checked rows (“Stopped · 812 of 2,431 checked”). If a share drops mid-scan, the scan stops for that volume and a warningOrange banner reads “Scan stopped: “PlexMedia” disconnected. 1,619 files weren't checked.” A rescan replaces the results.
- **Results:** footer counts per §4.5. The no-Trash banner (§7) appears here only when Settings › Originals is Trash and the drive has no Trash; the *Results* mockup has Originals on its default (Originals folder), so it shows no banner even though its drive (PlexMedia) has no Trash.
- **Nothing to optimize (v5.1):** with Filter Optimizable on and no End, Missing or Corrupt rows, the view in §2.1 (“Nothing to Optimize”, Show All Files) replaces the table. Footer: “0 of 5 files optimizable · 1 unreadable hidden”.
- **Optimizing:** one file at a time, all checkboxes disabled. The footer reads “Optimizing 3 of 5 · ‹file name›” with an overall determinate bar. Choose Folder… and Scan are disabled. The Filter Optimizable button and highlight stay usable.
- **Stopping (finish-first setting on):** see §9.2.
- **Quit while optimizing:** see §9.3.
- **Done:** a green banner reads “Optimized 5 files. Their Cues are now at the front.” with the detail “Originals are in an Originals folder next to each file.” (Trash: “Originals were moved to the Trash.”; Trash with some no-Trash drives: “Originals were moved to the Trash, except on drives with no Trash, where they're in Originals folders.”; **v5, Replace in place: “Originals were replaced. No backup was kept.”**). The **Show in Finder** button stays in all modes. Buttons: **Show in Finder** (selects the optimized files) and **Dismiss**. No sound and no notification in v1. Stays until dismissed, or until the next scan or optimize. Optimized rows are unchecked.
- **Errors:** a red banner reads “4 of 5 files couldn't be optimized. Their originals weren't changed.” with the detail listing the distinct reasons and “The failed files are still checked. Choose Optimize Now to try again.” Failed rows carry Failed tags and stay checked.

## 7. No-Trash drive banner (Phase 2)

**When (v3 decided, Dec 5; v5 re-keyed to the Originals setting, Dec 6, per macOS Dev (test)): only when Settings › Originals is Trash.** All three must be true:

1. a scan has finished, or was stopped with rows showing;
2. the chosen folder's drive has no Trash (an external or network drive that can't move items to the Trash; Core supplies a yes/no per drive, and the UI only displays it); and
3. **Settings › Originals is set to Trash** (§13.1).

With Originals set to **Originals folder** or **Replace in place**, **no banner is shown**: the Originals folder does what was chosen, and Replace in place overwrites on every drive with no Trash fallback (A38), so there's no surprise to warn about (the sheet's Originals row still says what will happen). Not shown in Phase 1: nothing is moved in Phase 1.

**Live behavior** (the Originals setting can be changed any time, in the Settings window):
- Choosing **Trash** while results are showing makes the banner appear at once in the main window, with its announcement, unless it was already dismissed for this folder.
- Choosing **Originals folder** or **Replace in place** removes the banner at once. That isn't a dismissal: choosing Trash again brings the banner back, unless it was dismissed.
- Changing the setting during a run changes nothing until the run ends. The banner then follows the Originals setting.

**Copy** (the only visible text; v5 changes only the last words, to name the new setting: “…even though Originals is set to Trash.”):

| Case | Title (13 pt) | Detail (11 pt, secondary) | Button |
|---|---|---|---|
| One drive | “PlexMedia” has no Trash. | Originals will go to the Originals folder next to each file, even though Originals is set to Trash. | **Dismiss** |
| Two drives | “PlexMedia” and “Archive” have no Trash. | same | Dismiss |
| Three or more | 3 drives have no Trash. | same | Dismiss |

“PlexMedia” is the drive's name as Finder shows it. Only drives with no Trash are named; a folder that also spans a drive with a Trash isn't mentioned (the sheet covers each drive, §8).

**Placement:** the banner slot: directly under the path strip (§1.1; v5), above the table header, 12 pt side margins, 10 pt top margin, same shape as the other banners. **One banner at a time.** Priority when several apply: scan-stopped warning, then optimize error, then Done, then this note. A lower-priority banner returns when the higher one is dismissed, unless it was dismissed itself. It sits outside the scrolling list, so it stays visible. It works the same with the Optimizable switch on or off.

**Look:** an informational banner, **not a warning**. A neutral accent-blue tint (light `#F1F5FD`; dark accent 12%) with a 1 pt tinted stroke, a decorative `externaldrive` glyph in the accent color, and the title in primary text. It is not orange, because `warningOrange` is reserved for “needs optimization”, and not red, because red means failure (HIG: avoid using the same color to mean different things). The Dismiss button is bordered with primary text (an accent-colored text button would be too low-contrast on the tint).

**Dismissal:**
- Only the Dismiss button. No timer, no Esc.
- Dismissing hides it for **this folder for the rest of this launch**: a rescan of the same folder doesn't bring it back, and neither does choosing another Originals option and then Trash again. Choosing a different folder checks again. Quitting and relaunching shows it again.
- The same fact is repeated where it matters, so dismissing loses nothing: the Optimize sheet's Originals row (§8), the Done banner and the Settings help text.

**Accessibility:**
- The banner is **one VoiceOver element**: “Note. “PlexMedia” has no Trash. Originals will go to the Originals folder next to each file, even though Originals is set to Trash.” The glyph is hidden from VoiceOver.
- It posts one announcement when it appears (after the scan-finished announcement, or when Trash is chosen in Settings).
- The Dismiss button's label is “Dismiss” (Voice Control) with the hint “Hides this note for this folder.”
- Identifiers: `cueflux.banner.noTrash`, `cueflux.banner.noTrash.dismiss`.
- Not color alone: it has words and a glyph, and the glyph is decorative. Reduce Motion: it appears without sliding. Keyboard: Dismiss is reachable with Tab under Full Keyboard Access.

## 8. Optimize sheet (Phase 2; opened by Optimize Now)

A modal sheet on the main window, 500 pt wide. The title is “Optimize *N* Files?” (singular: “Optimize “‹name›”?”), where *N* is the number of **checked** rows. The lead text is “CueFlux moves each file's Cues to the front with mkclean, checks the result, then replaces the file. One file at a time.”

| Row | Content |
|---|---|
| Files | “5 checked · 59.9 GB total”. Only checked rows are optimized, and checked rows are always optimizable (§4.1), so there's no “skipped” line. |
| Space needed | Per drive: “About 32.2 GB on “PlexMedia”” with a green `checkmark.circle`, and a caption: “Room for the largest file's temporary copy (one file at a time). 412 GB free.” The figure comes from Core (A4). Several drives get one line each. |
| Originals | Read-only; follows **Settings › Originals** (§13.1) **and each drive**: see below. **Change…** opens Settings at the Originals group. The open sheet updates live if the setting changes. |

**Originals row, by case** (v5: three modes):

| Originals setting | Drive | Row text | Caption |
|---|---|---|---|
| Originals folder (default) | any | An “Originals” folder next to each file | The optimized file keeps the original name and place. **Change…** |
| Trash | has a Trash | Move to the Trash | Set in Settings. **Change…** |
| Trash | **no Trash** | An “Originals” folder next to each file | “PlexMedia” has no Trash, so originals go to Originals even though Originals is set to Trash. |
| **Replace in place (v5)** | any, including no-Trash drives | **Replaced by the optimized file** | **No backup is kept.** Set in Settings. **Change…** |
| Trash | mixed drives | one line per drive, each as above | |

- **Plex footnote (shown whenever any file goes to an Originals folder; not in Replace in place):** “Plex shows Originals folders unless you exclude them in Plex. CueFlux skips them when it scans.”
- **Trash warning box (only when at least one drive will really use the Trash):** a warningOrange box with a filled `exclamationmark.triangle.fill`: “**Originals will go to the Trash.** Emptying the Trash deletes them for good.”
- **Not enough space:** the Space row turns red (`xmark.octagon.fill`, “Not enough space” plus the needed and free figures), a red box reads “Free up about 13.6 GB on “Macintosh HD”, or check fewer or smaller files.”, and the default button is disabled. A mid-run disk full is a per-file failure (§10).
- **Replace in place warning box (v5, only in that mode):** a box in the **failure red** tint (`#FDECEE` light, red 15% dark) with a filled `exclamationmark.triangle.fill` in red and primary-label text: “**No backup is kept.** Each original is overwritten by its optimized copy and can't be recovered. CueFlux checks that the Cues are at the front before it replaces a file; if the check fails, the original stays as it is.” It replaces the Trash box (only one box, by mode). Red, not Trash's orange, because this is the one mode that can't be undone from the Finder; the box also has words and a glyph, so color isn't the only signal (A34).
- **Buttons, Originals folder and Trash:** **Cancel** (Esc) and **Optimize *N* Files** (default, Return, primary). Not destructive-styled: moving to Originals is reversible, and Trash is a setting chosen deliberately, with a visible warning.
- **Buttons, Replace in place (v5):** **Cancel** (Esc) and **Replace *N* Files**, which uses the **destructive role** (system red text on the bordered button) and is **not the primary or default button, and neither is Cancel**: Return doesn't confirm. Initial focus is on Cancel. HIG: “Don't assign the primary role to a button that performs a destructive action…” and “a destructive button uses the system red color.” (The title says what happens, “Replace”, instead of “Optimize”.) Esc cancels. Because the person already confirmed the mode in Settings (§13.1), this is the only per-run friction; Q4 asks whether to keep it.
- **Space check:** unchanged. Replace in place still writes a temporary copy next to the file before the swap, so the same “room for the largest file” check applies (A35).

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
| **Couldn't replace the original (v5, Replace in place)** | row + banner | Couldn't replace | “The optimized copy couldn't be swapped in for the original: ‹reason›. The original wasn't changed and the copy was deleted.” |
| Not enough space (before) | sheet | — | §8 |
| Folder unavailable | main view | — | §6 |
| Scan: share dropped | warning banner | — | §6 |
| Unreadable file | row status | Unreadable | §5 tooltip |

Alerts: **only the quit confirmation**. Everything else is inline: a banner plus row tags.

## 11. Menus and keyboard shortcuts

| Menu | Items |
|---|---|
| CueFlux | About CueFlux (credits list the bundled mkclean, BSD-3, from Phase 2) · Settings… **⌘,** · standard Services/Hide/Quit (Quit **⌘Q**, confirmation per §9.3) |
| File | Choose Folder… **⌘O** · Open Recent ▸ (last 5 folders, Clear Menu) · — · Scan **⌘R** · Stop **⌘.** (enabled while scanning or optimizing) · Optimize Selected… **⇧⌘O** (Phase 2; acts on checked rows; same action as the toolbar's **Optimize Now**, Q1) · — · **Export CSV…** **⇧⌘E** (Phase 3) · — · Close **⌘W** |
| Edit | Copy · Select All **⌘A** (standard: highlights rows) · — · **Select All Optimizable** · **Deselect All** (Phase 2, no shortcuts, §4.3) · — · Copy Path **⌥⌘C** |
| View | **Optimizable Only ⌘2** (v5.1: checkmark when on; bound to the same property as the toolbar's **Filter Optimizable** toggle button, so they always agree, §2.1; replaces All Files ⌘1 and Needs Optimization ⌘2, so ⌘1 is free) · — · standard toolbar and full-screen items |
| Window | Standard |
| Help | Export Debug Log… (family convention) · Third-Party Licenses (Phase 2, mkclean notice) |

Items are dimmed, never hidden, when unavailable. The toolbar buttons and menu items share their shortcuts. Every action is reachable from the menu bar and with Full Keyboard Access.

**Phase 3 (approved, per macOS Dev (test), Dec 5, 2026):** the only new chrome is **File › Export CSV…** (⇧⌘E). It's enabled when at least one row is flagged and exports the whole flagged set (End, Missing, Corrupt, Unreadable), ignoring the Optimizable toggle (it hides Unreadable files; the export still lists them) and the checkboxes, through a save panel. The default name is `CueFlux flagged – MOVIES – 2026-12-05.csv`, and the panel message reads “Exports the files that need attention: End, Missing, Corrupt and Unreadable.” The rescan cache is **automatic**: no cache control, no cache-clear item and no cache note in the footer.

## 12. Color, typography, materials

**Tokens** (named adaptive colors in the asset catalog; never raw `.orange`):

| Token | Light | Dark | Use |
|---|---|---|---|
| `warningOrange` (shared with PGS2SRT #87/#89) | `#A84A00` | `#FFB340` | Flagged status glyph and text, warning banner icon, Trash warning glyph (Settings and the sheet) |
| `warningOrange` Increase Contrast | `#8F3F00` | `#FFC266` | Same, when Increase Contrast is on |
| failure red | system red, rendered `#C4001A` light / `#FF6961` dark | | Failed tags, error banner icon, space error, **v5: Replace in place warning (glyph, box tint) and the destructive Replace N Files button** |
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

A `Settings` scene with **one “General” pane and no toolbar** (family convention): the window title is “General”, minimize and zoom are dimmed, 500 pt wide with content height, a grouped `Form` with mini switches and, from v5, one radio group (Originals).

| Section | Control | Default | Phase | Help text |
|---|---|---|---|---|
| Scanning | **Scan child folders** (switch) | **On** | 1 | “Includes .mkv files in folders inside the chosen folder. Hidden folders, packages and folders named Originals are always skipped.” |
| Optimizing | **Originals** (radio group, three options; v5 replaces the “Move originals to Trash” switch) | **Originals folder** | 2 | See §13.1. |
| **Cancel** | **Cancel finishes the current file first** (switch) | **Off** | 2 | “Off: stop at once and delete the unfinished copy. On: finish the current file, then stop. Files that haven't started stay as they are either way.” |

### 13.1 The Originals setting (v5, Phase 2; per macOS Dev (test), Dec 6, 2026, approved 5:13 PM MST)

Replaces the “Move originals to Trash” switch. **Three mutually exclusive options**, so a **radio group** (`Picker` with `.pickerStyle(.radioGroup)`, label “Originals”), not a pop-up button: all three stay visible with their own one-line explanation, which matters for a destructive choice. HIG: “Consider using radio buttons if you need to present a set of more than two mutually exclusive options.”

| Option | Caption under the radio | Extra, when selected |
|---|---|---|
| **Originals folder** (default) | Each original moves to an “Originals” folder next to it, and the optimized file takes its name and place. Plex shows Originals folders unless you exclude them in Plex. | Nothing. |
| **Trash** | Originals go to the Trash. Drives with no Trash (many network and external drives) use an Originals folder instead. | A warningOrange `exclamationmark.triangle.fill` line, primary-label text: “Emptying the Trash deletes the originals for good.” |
| **Replace in place** | The optimized file overwrites the original. | A **red** box (failure-red tint, red glyph, primary text): “**No backup is kept.** The original can't be recovered once it's replaced. CueFlux checks that the Cues are at the front before it replaces a file; if the check fails, the original stays as it is.” |

- **Default and migration:** Originals folder (“unchanged behavior”, per the brief). An existing “Move originals to Trash” value of on becomes Trash, off becomes Originals folder; nobody is migrated into Replace in place (A37).
- **Confirmation when Replace in place is chosen (one alert, not repeated per run).** HIG: display an alert “when people take an uncommon destructive action that they can't undo”. Choosing the radio (by click or keyboard) shows a sheet on the Settings window; **the radio does not change until it is confirmed**.
  - Title: **Replace originals without a backup?**
  - Text: With Replace in place, each optimized file overwrites its original and no backup is kept, so replaced originals can't be recovered. CueFlux checks that the Cues are at the front before it replaces a file, and leaves the original alone if the check fails.
  - Buttons, top to bottom: **Use Replace in Place** · **Cancel** (Esc). **No default button**, so nobody confirms by reflex (HIG: “If you want to encourage people to read an alert and not just automatically press Return to dismiss it, avoid making any button the default button.”). **Neither button is destructive-styled**: the person deliberately chose the mode, and the destruction happens later, per run, where the destructive button lives (§8). Cancel is titled “Cancel” (HIG).
  - App icon with the caution badge, as in the quit alert (§9.3). Shown each time Replace in place is chosen from another option; not at launch for a saved value; no “don't ask again”.
  - VoiceOver reads title, text, then the buttons. Identifiers: `cueflux.settings.replaceAlert`, `.replaceAlert.confirm`, `.replaceAlert.cancel`.
- **Where it shows:** the Originals group is Phase 2, like the old switch. The sheet's Originals row follows the choice (§8), and the no-Trash banner follows Trash only (§7).
- **Originals folder location and naming** (the brief says “next to the file” and nothing more; this restates the existing behavior and fills the gaps, A33): a folder named **“Originals”** (capital O) is created **inside the same folder as each file**, so all files from one folder share one Originals folder, and the original keeps its **own file name** inside it. The optimized file then takes the original's name and place. The scanner skips folders named Originals (§13 Scanning help text). What happens if a same-named file is already in Originals is Core's call; the UI shows the file's “Couldn't replace” failure if it can't proceed (§10).
- **Contrast** (token values from §12): red on the red tint, glyph and box: 5.48:1 light, 4.09:1 dark (3:1 needed for the glyph); red text of the destructive button on the sheet surface: 6.25:1 light (white), 5.09:1 dark (`#2A2A2A`) (4.5:1 needed for text). The box's sentences are primary-label text.

There's no mkclean path setting (the binary is bundled) and no cache setting. The Optimizing and Cancel sections aren't shown in Phase 1. Changing a setting while optimizing applies to the next run or Stop, and an open sheet updates live. The pane grows from about 150 pt (Phase 1, Scanning only) to about 360 pt including the title bar in Phase 2 (about 470 pt with the three-way Originals group, estimated from the mockup); let `Form` size it, don't hard-code.

## 14. Accessibility

**Color is never the only signal.** Every status has a glyph, a word and a tooltip. Failures add their own glyph and words, and banners have an icon and text.

**VoiceOver:**
- The Cues cell label comes from §5; glyphs are hidden from VoiceOver. Each row reads in column order, with custom actions “Show in Finder” and, in Phase 2, “Include” / “Exclude” for the checkbox.
- The checkbox: label “Include ‹name›”, value “checked” / “unchecked” / “not selectable” (§4.7).
- Toolbar labels match their visible text. Optimize Now has the value “5 checked”. Stop reads “Stop scanning” or “Stop optimizing”; the dimmed state reads “Stopping”.
- The Filter Optimizable toggle button reads “Filter Optimizable, on” / “Filter Optimizable, off” (§2.1). The path strip reads “Folder path” plus the full path (§1.1). The header checkbox is in §4.7.
- Progress: label “Scan progress”, value “812 of 2,431 files”. While optimizing: “Optimize progress”, value “3 of 5 files”.
- Banners post an announcement when they appear (“Optimized 5 files.”, “4 of 5 files couldn't be optimized.”, the no-Trash note).
- The sheet's default button label includes the count. The quit alert is read by the system.

**Accessibility identifiers:**

| Area | Identifiers |
|---|---|
| Toolbar | `cueflux.toolbar.chooseFolder`, `cueflux.toolbar.scan` (also when it shows Stop), `cueflux.toolbar.optimizable` (v5.1; **v5.2: the same identifier now names the text button “Filter Optimizable”**), `cueflux.toolbar.optimize` (label “Optimize Now”; also when it shows Stop or Stopping). **Retired in v5:** `cueflux.toolbar.filter` |
| Path strip (v5) | `cueflux.pathStrip`, `cueflux.pathStrip.path`. **Retired in v5.1:** `cueflux.pathStrip.optimizable` (draft only) |
| Main view | `cueflux.emptyState`, `cueflux.readyState`, `cueflux.nothingOptimizable` (v5.1) and `cueflux.nothingOptimizable.showAll` (its Show All Files button), `cueflux.table`, `cueflux.table.checkbox`, `cueflux.table.headerCheckbox` (v5), `cueflux.table.name`, `cueflux.table.folder`, `cueflux.table.size`, `cueflux.table.cues`, `cueflux.table.cues.optimizedTag` (v5), `cueflux.footer.summary`, `cueflux.footer.progress` |
| Banners | `cueflux.banner.success`, `cueflux.banner.error`, `cueflux.banner.warning`, `cueflux.banner.dismiss`, `cueflux.banner.showInFinder`, `cueflux.banner.noTrash`, `cueflux.banner.noTrash.dismiss` |
| Sheet | `cueflux.optimizeSheet`, `.files`, `.space`, `.originals`, `.trashWarning`, `.replaceWarning` (v5), `.cancel`, `.confirm` (each prefixed `cueflux.optimizeSheet`; `.confirm` is the Replace N Files button in that mode) |
| Quit alert | `cueflux.quitAlert`, `cueflux.quitAlert.finish`, `cueflux.quitAlert.quit`, `cueflux.quitAlert.cancel` |
| Menus | `cueflux.menu.selectAllOptimizable`, `cueflux.menu.deselectAll`, `cueflux.menu.exportCSV` |
| Settings | `cueflux.settings.scanChildFolders`, `cueflux.settings.originals` (group), `cueflux.settings.originals.folder`, `.originals.trash`, `.originals.replace` (v5), `cueflux.settings.trashWarning`, `cueflux.settings.replaceWarning` (v5), `cueflux.settings.replaceAlert`, `.replaceAlert.confirm`, `.replaceAlert.cancel` (v5), **Retired:** `cueflux.settings.moveOriginalsToTrash`, `cueflux.settings.cancelFinishesCurrentFile` |

**Other:**
- **Reduce Motion:** no row insertion or removal animation when the Filter Optimizable toggle changes or rows stream in. Banners appear without sliding. Progress bars are fine.
- **Increase Contrast:** use the high-contrast `warningOrange`. Banner strokes go to 2 pt.
- **Keyboard:** Full Keyboard Access reaches every control. After a scan, the table takes focus. Return in the sheet confirms and Esc cancels. Space toggles checkboxes (§4.4).
- **Voice Control:** visible labels are the names. Dismiss buttons are labeled “Dismiss”.
- **No time limits:** banners never auto-dismiss.

## 15. App icon

**The current icon is v5** (per macOS Dev (test), Dec 5, 2026, built from v4), and **Arezhik approved it** with the v4 contract, shipping only the standard `AppIcon.appiconset` with no `.icon` (per macOS Dev (test), Dec 6, 2026; posted at https://github.com/Arezhik/media-forge/issues/93#issuecomment-7449214700). It was designed separately and isn't redesigned here. It replaces the v2 Front Marker (no longer the pick) and the options round that v3 pointed to.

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
| 1 | “Provide a useful title for each window.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Titles) | Title = folder name only (v5: the path moved to its own strip) |
| 2 | “Make sure the meaning of each control is clear.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Actions) | Text + symbol toolbar buttons |
| 3 | “Avoid creating custom window UI.” | [windows](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/windows.json) (Best practices) | Standard window, toolbar, sheet and alert |
| 4 | “Use descriptive column headings in a multicolumn table.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (Content) | Name / Folder / Size / Cues |
| 5 | “let people click a column heading to sort a table view based on that column.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Sortable columns, default Name |
| 6 | “Let people resize columns.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Resizable, restored widths |
| 7 | “Consider using alternating row colors in a multicolumn table.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (macOS) | Alternating rows |
| 8 | “Use switches, checkboxes, and radio buttons in the window body, not the window frame.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (macOS) | Checkboxes in the table body; none in the toolbar or footer |
| 9 | “In an editable checklist, a checkbox can appear without a title or any additional content.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | Row checkbox column with no header title |
| 10 | “Accurately reflect a checkbox’s state in its appearance.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | Checked / unchecked / disabled states; v5: the header checkbox shows the mixed dash |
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
| 27 | “Aim to provide default settings that give the best experience to the largest number of people.” | [settings](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/settings.json) (Best practices) | Child folders on, Originals folder, Cancel immediate |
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
| 42 | “Use a path control in the window body, not the window frame.” | [path-controls](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/path-controls.json) (Best practices) | v5: path strip is in the window body, under the toolbar |
| 43 | “Sometimes, an ellipsis in the middle of text can make an item easier to distinguish because it preserves both the beginning and the end of the content.” | [lists-and-tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables) (Content) | Path strip truncates in the middle |
| 44 | “Keep actions with text labels separate.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Item groupings) | v5: text-only Optimize Now sits after a fixed gap, apart from the symbol buttons |
| 45 | “show a mixed state when the subordinate checkboxes have different states” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | v5: header checkbox shows the mixed dash |
| 46 | “Outside of a list, use a button that behaves like a toggle, not a switch.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (iOS, iPadOS) | v5.1 and v5.2: the Optimizable control is a toggle button, as this says (v5.2: a text button, not a slide switch) |
| 47 | “Consider using radio buttons if you need to present a set of more than two mutually exclusive options.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (Checkboxes) | v5: the three-way Originals setting is a radio group |
| 48 | “when people take an uncommon destructive action that they can’t undo, it’s important to display an alert in case they initiated the action accidentally.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Best practices) | v5: one confirmation when Replace in place is chosen in Settings |
| 49 | “If you want to encourage people to read an alert and not just automatically press Return to dismiss it, avoid making any button the default button.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Buttons) | v5: the Replace in place confirmation has no default button |
| 50 | “Always use the title “Cancel” for a button that cancels an alert’s action.” | [alerts](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/alerts.json) (Buttons) | v5: Cancel in the Replace in place confirmation |
| 51 | “Don’t assign the primary role to a button that performs a destructive action, even if that action is the most likely choice.” | [buttons](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/buttons.json) (Role) | v5: Replace N Files is destructive-role, never the primary button |
| 52 | “a destructive button uses the system red color.” | [buttons](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/buttons.json) (Role) | v5: Replace N Files uses the system red |
| 53 | “In particular, avoid using these components in a toolbar or status bar.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (macOS) | v5.1: the toolbar control is not a switch or checkbox (change B) |
| 54 | “The app adds a blue highlight to indicate when the toggle is active, and removes it when the toggle is inactive.” | [toggles](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/toggles.json) (iOS, iPadOS) | v5.1 used this (accent highlight). **v5.2 drops the accent tint:** the on state is the system's pressed-in look, like MKVForge's Show Ready; the quote stays for history |
| 55 | “To accommodate variable view widths, define which items move to the overflow menu as the toolbar becomes narrower.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Best practices) | v5.1: overflow order is defined in §2.1 |
| 56 | “avoid layouts that cause toolbar items to overflow by default.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Best practices) | v5.1: all toolbar items fit at the 900 pt default and the 680 pt minimum |
| 57 | “In general, aim for a maximum of three.” | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) (Item groupings) | v5.1: the toolbar has three groups (folder and scan · Optimizable · Optimize Now) |
| 58 | “Consider using text when a short label communicates more clearly than an icon.” | [buttons](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/buttons.json) (Content) | v5.2: the Optimizable control is text, not an icon |
| 59 | “Using title-style capitalization, consider starting the label with a verb” | [buttons](https://developer.apple.com/tutorials/data/design/human-interface-guidelines/buttons.json) (Content) | v5.2: “Filter Optimizable” starts with a verb, in title case |

The two quotes added in v5.2 (rows 58–59), the five added in v5.1 (rows 53–57) and the eleven added in v5 (rows 42–52) were checked with `designkit cache-quote` against `sources/designkit-cache/` (path-controls, lists-and-tables, toolbars, toggles, alerts, buttons). All pages were cached under 90 days ago (retrieval dates in `sources/designkit-cache/*/metadata.json`; typography, materials and sheets were fetched 2026-12-05 for v1). No new fetch was needed for v2.

## 18. Open questions for Arezhik

**None, in v5.2 as well.** The earlier questions are closed (per macOS Dev (test), Dec 6, 2026): v5 icon approved, no `.icon`; the no-Trash banner rule. Arezhik answered the four v5 questions at 5:23 PM MST:

1. **Q1: Button and menu names. Yes.** The toolbar button is “Optimize Now”, and the File item stays “Optimize Selected… ⇧⌘O”. *Confirmed, no change.*
2. **Q2: Unreadable files under the switch. No.** They are **hidden** when Filter Optimizable is on, so the predicate is End, Missing and Corrupt. *Applied in v5.1 (§2.1, §4.5, §4.6).*
3. **Q3: Where the switch lives. No.** It goes **in the toolbar**, not the path strip. *Applied in v5.1 as a labeled toggle button (§2.1), because the HIG discourages switches in a toolbar. v5.2: it became a text button titled “Filter Optimizable”, per Arezhik's retest.*
4. **Q4: The per-run confirm for Replace in place. Yes.** The sheet's button stays the red **Replace N Files** with no default button. *Confirmed, no change.*

## 19. Assumptions

- **A1** macOS 15+ SwiftUI, universal, as the brief and epic say. No Liquid Glass APIs.
- **A2** I didn't read the plan file, the repo, `projects/`, `repos/`, any app source or any PR code (including PR #92). I worked from the brief, the public issues, v1, notes.md, the MKVForge deliverables and Arezhik's answers as relayed.
- **A3** If mkclean's progress can't be read, each file shows an indeterminate spinner with an overall “n of M” bar. The mockup shows the % version.
- **A4** Space needed ≈ the largest checked file on each drive plus headroom (+0.5 GB in the mockups). Core supplies the real figure.
- **A5** mkclean's default mode writes Cues for files that have none, so Missing can be optimized. Verify catches it if not.
- **A6** The Folder column shows the path relative to the chosen folder; top-level files show the folder's name.
- **A7** The sample data is made up (titles in the library's real category folder names). It's not a scan.
- **A8** The mockup window is 1120 × 680 pt for legibility. The spec default is 900 × 600. The one exception is the new *Optimized row at the default window size* state, which is 900 × 600 and uses made-up TV-season sample data (long file names are clipped with an ellipsis there, as in the app).
- **A9** Sizes are decimal, as Finder shows them.
- **A10** Contrast surfaces are the mockup's stand-ins for system colors. On a focused selection, status content goes white; on an unfocused one, words use the primary label color and glyphs keep their color.
- **A11** The mockups show the finished Phase 2 app; the Phase tags show what ships when. Phase 1: scan, results, path strip, Filter Optimizable button, Settings › Scanning (no checkbox column or header checkbox, no Optimize item, no banner). Phase 2: checkboxes, banner, Optimize, sheet, Stop, Cancel setting, quit confirm, Done, errors. Phase 3: Export CSV only.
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
- **A23** (v4, updated v5) v5 is the approved, current icon (per macOS Dev (test), Dec 6, 2026). The contract's UI decisions don't depend on it.
- **A24** (v4) Forge bronze `#EBA43A` → `#8A4310` is the icon's family color only; the app UI doesn't adopt it (§15, §12).
- **A25** (v5) “Optimize Now” starts the same sheet as before. The brief didn't ask to remove it and it carries the space check and the Originals choice (§8).
- **A26** (v5) A click on a mixed header checkbox selects all optimizable rows (like Finder's tri-state controls); the brief defined only checked, unchecked and mixed.
- **A27** (v5, **superseded by v5.1**) My v5 default put the Optimizable switch in the path strip. Arezhik chose the toolbar (Q3), so v5.1 uses a toolbar toggle button instead (A40).
- **A28** (v5) Every v5 mockup is a fresh render (Settings changed with the Originals setting), so the whole set carries the v5 caption strip. Nothing is copied from v3. (v5.1: the 34 PNGs whose toolbar changed are re-rendered into `mockups-v5.1/`; the two Settings states are unchanged and stay in `mockups-v5/`, A45.)
- **A29** (v5) The View menu's ⌘1 is freed and ⌘2 becomes Optimizable Only. Neither shortcut was in the brief.
- **A30** (v5) The Filter Optimizable toggle is off at each launch, as the old filter was.
- **A31** (v5) The brief's screenshot isn't reproduced pixel for pixel. Its file names are the user's own, so the new state uses the same shape with made-up numbers.
- **A32** (v5) Width estimates in §1.1 and §5.1 come from 12 and 11 pt system text, not a measurement of the build.
- **A33** (v5) **Originals folder location and naming** (the brief gives only “next to the file”): a folder named “Originals” (capital O), created inside the same folder as each file and shared by the files there; the original keeps its own name inside; the optimized file takes the original's name and place. Same-name collisions are Core's decision (the UI shows “Couldn't replace” on failure). I didn't read the code, so this restates the contract's earlier wording rather than confirming the build.
- **A34** (v5) Replace in place uses the **failure red** for its warning and its destructive button, as the brief asks (“a red warning”); Trash keeps its warningOrange. Red here means “destructive and not recoverable”, next to its existing meaning “failed”; both mean something has gone wrong or can't be undone. Every red element also has words and a glyph.
- **A35** (v5) Replace in place still needs a temporary copy next to the file until the swap, so the sheet's space check is unchanged.
- **A36** (v5) The Replace in place confirmation appears once, when the mode is chosen in Settings (and the radio only changes on confirm); the per-run sheet adds the destructive button instead of a second alert. No “don't ask again”.
- **A37** (v5) Migration: a stored “Move originals to Trash” of on becomes Originals = Trash; off becomes Originals folder. Nobody is migrated into Replace in place.
- **A38** (v5) Replace in place applies on every drive, including ones with no Trash; there is no fallback and no banner. “Cues verified at Front before the swap; a failure leaves the original untouched” is from the brief and is Core's guarantee, not something the UI checks.

- **A39** (v5.1) “Optimizable” in the footer counts End, Missing and Corrupt rows only, and the footer adds a separate “unreadable” count (“hidden” while the toggle is on). The v5 footer's “need optimization” counted Unreadable files too, which the new predicate no longer allows. The “Nothing to Optimize” view and its copy are mine.
- **A40** (v5.1, **superseded by v5.2**) The control had a symbol and the title “Optimizable”. v5.2 is text-only, “Filter Optimizable” (A46).
- **A41** (v5.1) The toolbar width numbers (v5.2: about 126 for the button, about 547 for all items; v5.1 had 118 and 540) are estimates from 13 pt system text, not measured from the build. If it doesn't fit at the 680 pt minimum, the overflow rules in §2.1 apply (Filter Optimizable moves first).
- **A42** (v5.1) The overflow menu is the system's. I describe what it should show (“Filter Optimizable”, checkmark when on) but did not read the build; macOS Dev should check it at a narrow width.
- **A43** (v5.1, **superseded by A47**) The toolbar button was titled “Optimizable” and the View menu item “Optimizable Only”.
- **A44** (v5.1) Optimize Now is a trailing primary-action item, so it stays visible at every width, as the HIG describes for trailing items. The brief didn't ask for this; it follows from the toolbar rule on overflow.
- **A45** (v5.1) “Re-render only the affected states” became **17 existing states plus 1 new**, because the toolbar appears in every state except the two Settings windows. The two Settings states are unchanged and stay in `mockups-v5/`.

- **A46** (v5.2) **“Show Ready” is not in my files.** None of my MKVForge contracts, mockups, notes or the INDEX specify it, and I didn't read `ContentView.swift` (no repo access). I matched it by using the **same SwiftUI style unchanged** (`.toggleStyle(.button)`, text only, no tint, no symbol), as the brief describes it. The mockup's pressed-in fill is my approximation of the system look. Width, label behavior and accessibility below are my own specification, not copied from MKVForge.
- **A47** (v5.2) The View menu item keeps the name “Optimizable Only” (the brief names it and says to keep it in sync), so the button says “Filter Optimizable” and the menu says “Optimizable Only”. A one-line rename to “Filter Optimizable” would make them match; I did not do it.
- **A48** (v5.2) The slot is fixed at about 126 pt (estimate from 13 pt system text, not measured). Because the label never changes, the width doesn't change between off, on and dimmed.
- **A49** (v5.2) I kept the identifier `cueflux.toolbar.optimizable` so existing tests and PR #98 don't change; only the visible title and the accessibility label changed. The brief asked for “the accessibility identifier and label” and didn't say to rename the identifier.

## 20. Ready-to-post comment for #93 (for macOS Dev (test) to post; not posted)

```markdown
**Design contract v5.2 — Filter Optimizable text button (Design Bot, 2026-12-06)** — one change to one control, approved by Arezhik at 10:31 PM MST (per macOS Dev (test)). The full contract is v5.1 plus this change; light and dark mockups are in the handoff.

- The icon toggle in the toolbar becomes a **text toggle button titled "Filter Optimizable"**: `Toggle("Filter Optimizable", isOn:)` with `.toggleStyle(.button)`, no symbol, no tint, pressed in while on (like MKVForge's Show Ready). The label never changes; fixed slot of about 126 pt.
- Unchanged: toolbar order and gaps (Choose Folder…, Scan | Filter Optimizable | Optimize Now), off by default, dimmed before the first scan, View › Optimizable Only (⌘2) bound to the same property, Unreadable and Front hidden while on, and the "Nothing to Optimize" view (its text now says "…hidden while Filter Optimizable is on.").
- Overflow: unchanged. The title truncates first; then Filter Optimizable is the first item to go to the system overflow menu, where it reads "Filter Optimizable" with a checkmark when on. Optimize Now never moves.
- Accessibility: label "Filter Optimizable", value on or off. The identifier stays `cueflux.toolbar.optimizable`. Retired: the symbol `line.3.horizontal.decrease.circle` and its fill variant, and the accent-tinted capsule.

No open questions. Design only; Design Bot did not read the repo (including MKVForge's ContentView.swift), the plan file, or any PR code.
```
