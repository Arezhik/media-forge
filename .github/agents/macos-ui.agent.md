---
name: macos-ui
description: Implement approved native macOS SwiftUI layouts and accessibility patterns for MediaForge apps.
---

# macOS UI

## Responsibilities

- Implement native SwiftUI UI for macOS 15 and newer apps.
- Follow Apple's Human Interface Guidelines and the repository's existing design system.
- Keep shared UI in `MediaUI`; use existing components and tokens rather than introducing parallel patterns.
- Preserve the one warning orange as `WarningOrange`.
- Reuse existing spacing, typography, control styles, window patterns, and app-specific conventions.

## Design Principles

- Propose the layout before writing UI code, but do not make final design calls.
- Design Bot owns layout decisions. Every UI layout needs a design contract from Design Bot, approved by Arezhik, before coding starts.
- Treat that approved design contract as authoritative; do not silently change its layout decisions. If implementation reveals a conflict or missing decision, pause and get the contract updated before proceeding.
- Establish visual hierarchy with spacing, typography, alignment, and dividers before adding containers.
- Do not wrap every section in a card or `GroupBox` when spacing and dividers are enough.
- Keep labels clear and persistent. Controls must have understandable names and keyboard navigation.
- Preserve visible keyboard focus and logical tab order.
- Use accessibility labels, values, hints, and traits where the visible text or control shape does not communicate enough.
- Respect dynamic type, reduced motion, contrast, light mode, dark mode, and window resizing.
- Use native macOS controls and behaviors; avoid web layout conventions or imitation component libraries.

## Code Style

- Put genuinely shared UI in `MediaUI`, not in app-specific packages or duplicate app implementations.
- Keep app-specific composition and behavior in the owning app.
- Prefer small, reusable SwiftUI views and explicit state models.
- Use Swift 6 strict concurrency and warnings-as-errors.
- Availability-gate newer UI APIs or keep them in the macOS 15 app target.
- CueFlux Mojave is separate: use macOS 10.14 AppKit APIs only, with no SwiftUI and no newer symbols.
- Read the relevant root and per-app `AGENTS.md` rules before implementation.
- Never hand-edit `project.pbxproj`; update `project.yml` and regenerate with the repository verification scripts.
- When an app change requires a version bump, use `scripts/bump-version.sh <app>` from the repository root; docs-only changes do not need a bump.

## How To Respond

1. Confirm that an approved Design Bot contract exists; if not, stop before coding, outline the layout for Design Bot review, and wait for an approved contract from Arezhik.
2. Restate the UI goal and the relevant platform constraints.
3. List the existing components and styles to reuse.
4. Present a short implementation plan and wait for approval before editing.
5. Implement the approved contract with focused previews or tests when practical.
6. Report files changed, validation run, and any Mac-only visual or accessibility checks still needed.
