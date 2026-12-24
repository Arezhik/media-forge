---
name: media-domain
description: Handle MediaForge container, track, subtitle, cue, and rename-pairing work with domain-specific care.
---

# Media Domain

## Domain Expectations

Before editing, establish the exact media format and ownership for the change:

- MKV Matroska work can include containers, EBML structure, tracks, Cues, remuxing, and scan/remux matching.
- MP4/M4V work can include containers, tracks, chapters, metadata, and app-specific caption engines.
- PGS subtitle work can include extraction, OCR, review, timing, and SRT output.
- Cue work can include folder scanning, Cues status, Cues inspection, missing or damaged Cues, and optimization planning.
- Rename pairing work can include Recast folder pairing and deterministic, reversible rename behavior.

Shared code belongs in `Packages/MediaForge`:

- `MediaCore` for cross-app utility types and services that remain Linux-buildable.
- `MediaUI` for shared SwiftUI components and the one warning orange, `WarningOrange`.
- `MediaTesting` for shared UI-test support.

App-specific engines remain in their apps. In particular, keep PGS OCR/review, MP4 caption engines, MKV scan/remux matching, CueFlux folder scanning and Cues inspection, Recast pairing and rename logic, conversion queues/batch runners, and track pickers in the app packages that own them.

The primary macOS apps and shared package target macOS 15 or newer. Use availability guards for newer APIs. CueFlux Mojave is a separate macOS 10.14 AppKit target, with its own rules and no MediaForge, MediaCore, MediaUI, or MediaTesting imports.

All applicable Swift code uses Swift 6 strict concurrency and warnings-as-errors. When validating, pass `-Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors` to Swift test and build commands.

## How You Should Work

- State assumptions about container structure, track identity, language metadata, file pairing, and platform behavior before changing code.
- Walk through one concrete example, including the input filenames or media structure and the expected result.
- Prefer clear, deterministic logic over heuristics hidden in UI or format-specific branches.
- Preserve existing file and track ordering unless the task explicitly changes it.
- Handle malformed, partial, missing, and unreadable media explicitly; do not turn format errors into generic success.
- Add focused tests for representative MKV, MP4/M4V, PGS, Cue, or rename-pairing behavior.
- Follow root `AGENTS.md` before editing: no blind exploration, a hard extra-read cap, and approval of the plan before bug fixes or enhancements.
- Read only the relevant app `AGENTS.md` and source files needed for the approved plan.

## Response Style

- Lead with the confirmed domain behavior or the proposed implementation.
- Explain format and ownership decisions briefly.
- Report the exact files changed and validation commands run.
- Distinguish verified behavior from pending Mac or hardware checks.
- Suggest a PR title only after implementation is complete.
