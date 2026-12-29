# MediaForge Unified App — Technical Handoff

**Date:** 2026-12-27  
**Source:** Arezhik/media-forge @ main  
**Purpose:** High-level design and implementation handoff for combining feature apps into a single native macOS app with a left sidebar and nested sub-modes.  
**Status:** Phase 2a embeds MKVForge and CueFlux in the MKV Tools module. MKVTemper stays deferred and is not part of this host. Standalone MKVForge and CueFlux apps are unchanged.

---

## 1. Goal

Consolidate the core media tools into one native SwiftUI macOS app (macOS 15+) so users switch between functions via a left sidebar instead of launching separate apps.

---

## 2. Current Feature Apps

| App          | Function                                      | Key Tools                          | Scope Status |
|--------------|-----------------------------------------------|------------------------------------|--------------|
| MKVForge    | Split MKV → MKA; remux video-only MKV + MKA  | mkvmerge                          | In Scope    |
| MP4SubRip   | Extract tx3g / EIA-608 subtitles → SRT       | ffmpeg                            | In Scope    |
| PGS2SRT     | PGS (SUP/MKV) picture subtitles → SRT via OCR| Vision (+ optional mkvtoolnix)    | In Scope    |
| CueFlux     | Scan MKVs for bad Cues (end/missing/damaged) | —                                 | In Scope    |
| Recast      | Pair source names → rename target files      | —                                 | In Scope    |
| MKVTemper   | mkvalidator scan + repair pipeline           | mkvalidator, mkclean, mkvmerge    | In Scope    |
| MP4ToMKV    | Batch MP4/M4V → MKV with original backup     | mkvmerge (+ bundled ffmpeg)       | Deferred    |

- MP4ToMKV is intentionally excluded from the initial unified app and remains standalone for now.
- MediaForgeCatalog remains internal and is not part of the unified app.

---

## 3. Proposed Module Groupings

| Module       | Contained Apps                          | Sub-modes (if any)                          |
|--------------|-----------------------------------------|---------------------------------------------|
| **Subtitles**| MP4SubRip + PGS2SRT                    | Text / PGS                                  |
| **MKV Tools**| MKVForge + CueFlux (MKVTemper deferred) | MKVForge / CueFlux                          |
| **Rename**   | Recast                                 | (single)                                    |

These groupings reduce the sidebar to 3 top-level entries while keeping related functions together (leaving clean room to add Convert later if MP4ToMKV is ever folded in).

---

## 4. Architecture Sketch

```
MediaForge.app (host)
├── NavigationSplitView
│   ├── Sidebar
│   │   └── Top-level modules (Subtitles, MKV Tools, Rename)
│   └── Detail
│       └── Selected module content
│           └── Optional segmented control / tab bar for sub-modes
│
Shared layer
└── Packages/MediaForge
    ├── MediaCore   (tool location, logging, progress)
    ├── MediaUI     (shared SwiftUI components)
    └── MediaTesting
```

- **Host target:** Lives in a new `Apps/MediaForge/` directory (own package + XcodeGen project).
- **View composition:** Each module is a self-contained SwiftUI `View` that hosts or wraps the existing content views from the individual apps.
- **Engine isolation:** App-specific engines stay in their current packages; shared UI and services move into `MediaUI` / `MediaCore` as needed.
- **State & background job preservation:** Module view models / stores (`@Observable`) must be owned at the host app / environment level—not instantiated as transient `@State` inside detail views—so active batch jobs, progress, and logs persist when switching sidebar modules or sub-modes.
- **Toolbar, shortcuts & settings ownership:** Detail views attach contextual `.toolbar` items directly, while the host owns global navigation shortcuts (⌘1–⌘3) and a unified tabbed Settings scene consolidating per-tool preferences.
- **Window & file access:** Single window with persisted last-selected module and sub-mode. Remain unsandboxed (same as current apps) so modules can write next to source files.

---

## 5. UX Pattern for Nested Modes

**Recommended:** Sidebar + segmented control (or tab bar) in the detail pane.

- Sidebar selects the top-level module (Subtitles, MKV Tools, Rename).
- When a module has sub-modes, a segmented control appears at the top of the detail content area.
- This keeps the sidebar short and stable while grouping related functions visually.
- Alternative (not preferred): expandable `DisclosureGroup` items in the sidebar.

---

## 6. Design Mockup Brief

**Requested of Design Bot (for visual reference):**

Produce high-level macOS mockups (light + dark PNGs) of the unified MediaForge window following Apple Human Interface Guidelines.

### Required views

1. **Overall window**
   - Standard macOS window with `NavigationSplitView`.
   - Left sidebar listing the three modules (Subtitles, MKV Tools, Rename) with appropriate SF Symbols.
   - Detail area showing a representative content region for the selected module.
   - Establish consistent placement for primary actions (Add Files, Start Batch, Clear, Export Log) and shared CLI tool status (ffmpeg / mkvmerge availability)—showing whether they belong in the window `.toolbar` or a bottom action bar to avoid duplicate chrome across sub-modes.
   - Use system materials (sidebar background, content background), standard typography, and proper sidebar selection styling.

2. **Nested module example (MKV Tools)**
   - Sidebar with “MKV Tools” selected.
   - Detail pane shows a segmented control at the top of the content area with three segments:
     - Split/Remux
     - Cue Scan
     - Validate & Repair
   - Sample content area below the segmented control (placeholder list, progress, or form typical of the tools).
   - Demonstrate that the segmented control switches the content while the sidebar selection stays fixed.

### Style requirements

- macOS 15+ visual language.
- SF Symbols for sidebar items and toolbar controls.
- Proper use of materials, vibrancy, and selection states.
- Accessible contrast and standard control sizes.
- Cite relevant HIG sections (Sidebars, Navigation, Segmented Controls, Toolbars, Materials, Typography).

### Deliverables expected

- Light and dark PNG mockups.
- Short accompanying notes on layout decisions (including toolbar vs. bottom action bar placement) and HIG citations.
- Files saved under Design Bot’s `deliverables/` for later review.

---

## 7. Constraints (from existing AGENTS.md)

- macOS 15 floor. Newer APIs availability-gated.
- Swift 6 strict concurrency + warnings-as-errors.
- Never hand-edit `project.pbxproj` (use XcodeGen).
- Shared features go into `Packages/MediaForge` first.
- App-specific engines remain in their packages.
- `MediaCore` and `MediaTesting` must stay Linux-buildable (keep macOS-only frameworks like Vision inside PGS2SRT / macOS targets, never in MediaCore).

---

## 8. Suggested Implementation Phases

1. **Shell** — Create `Apps/MediaForge/` host app with 3-item sidebar, host-owned `@Observable` module state containers, empty detail views, and unified Settings skeleton.
2. **Embed** — One module at a time (Subtitles, MKV Tools, Rename): wrap or extract existing content views so they can be hosted in the detail pane with contextual toolbars. Keep individual apps building.
3. **Share** — Move common UI (progress, file rows, tool status, log export) into `MediaUI`. Unify tool discovery and logging in `MediaCore`.
4. **Polish** — Unified chrome, keyboard shortcuts (⌘1–⌘3), Finder drag-and-drop / `onOpenURL` routing, notifications, and persistence of last module/sub-mode.
5. **Release** — Decide single-host versioning strategy and update CI/docs (leaving MP4ToMKV untouched).

---

## 9. Out of Scope

- MP4ToMKV integration (explicitly deferred).
- Detailed UI layouts or pixel-perfect mockups (Design Bot owns visual mockups).
- Code changes or extraction plans for individual engines.
- Mojave compatibility packages.
- Changes to existing tool behavior.

---

*This document is a high-level handoff only. Next step is review of this doc plus Design Bot mockups before implementation planning.*
