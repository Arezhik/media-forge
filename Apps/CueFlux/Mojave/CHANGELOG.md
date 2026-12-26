# CueFlux Mojave

## 1.6.4 (14)

Fix: Optimize stays responsive with thousands of files. The confirm sheet checks each drive once, and the results list updates the changed row on a short timer instead of redrawing the whole table for every file (#187)

## 1.6.3 (13)

Added: the debug log records memory, disk, sleep, and drive changes while CueFlux is running, including while the window is busy; failed files log their reason; hang lines show the real activity (#186)

## 1.6.2 (12)

Fix: Optimize no longer fails when a file name or its folder contains accents, an en dash, or other non-ASCII characters (#162)

Fix: a cached scan no longer freezes the window when a thousand remembered files arrive at once

## 1.6.1 (11)

Fix: the "quit unexpectedly last time" prompt no longer reappears on every launch after a normal quit, and a hang alert is no longer raised when only the monitor timer was delayed (#163)

## 1.6.0 (10)

CueFlux remembers the Cues of files it has already read, so a rescan skips unchanged files, and File > Export CSV… saves the files that need attention (End, Missing, Corrupt, Unreadable) as a CSV (#96)

## 1.5.1 (9)

Fix: Stop with finish first now lets the file that is running finish, then stops without starting the next file (found in #158)

## 1.4.1 (8)

The results list reuses its sorted and filtered rows instead of recomputing them for every cell, so a long scan stays responsive while optimizing (#132)

## 1.4.0 (7)

Diagnostics core: real-home log redaction, run breadcrumbs with a 5 s heartbeat, caught-exception logging, crash and hang breadcrumbs, clean-exit marker, Debug-only Diagnostics menu (#131 #133)

## 1.3.0 (6)

Help menu with Export Debug Log… and Third-Party Licenses; the debug log is turned on at launch (#131)

## 1.2.0 (3)

Another folder: originals move to a chosen folder keeping the folder layout; the sheet shows the destination and blocks with a red note when it is not ready; the finish banner names the destination (#124 #125 #126 #127)

## 1.1.1 (2)

Fix the missing toolbar buttons (wrong NSToolbarDelegate selector) and the misaligned path strip; log toolbar state to the debug log (#121)

The banner spans the window, the footer shows the optimize percent beside the bar, and each row shows live optimize progress (#122)

## 1.1.0 (1)

Add the CueFlux Mojave app target: Intel-only, macOS 10.14, CI zip artifact (#103)
