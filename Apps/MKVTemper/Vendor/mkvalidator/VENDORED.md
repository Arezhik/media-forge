# Vendored mkvalidator

Source snapshot for the MKVTemper Phase 0 tools. This directory is a plain source drop, not a git submodule.

- Source: `Arezhik/foundation-source-poc` commit `289c47e`.
- Upstream baseline: `Matroska-Org/foundation-source` commit `d697611`.
- Changes on top of that baseline:
  - PR #1 grouped help (`-h` / `--help`).
  - PR #2 `array.c` alignment crash fix (pad so `datahead` matches `dataheaphead` after `alignas(max_align_t)`).
  - PR #3 opt-in read/write buffer flags. They stay off unless a flag is passed.
- `mkvalidator.c` is kept stock unbuffered. `SFLAG_BUFFERED` stays commented out on the open call.

No ERR/WRN message strings changed between `d697611` and `289c47e`. The diagnostic catalog pins `mkvalidatorCommit` `289c47e` and `upstreamBaseline` `d697611`.
