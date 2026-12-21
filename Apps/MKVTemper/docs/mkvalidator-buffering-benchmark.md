# mkvalidator buffering benchmark

Host: CENCOM (Windows x64, NTFS).

`mkvalidator` was cross-compiled from `Arezhik/foundation-source-poc` commit `289c47e` with `x86_64-w64-mingw32-gcc`. Each run used `--quiet` on `test800.mkv`.

| File | Size |
| --- | --- |
| `test800.mkv` | 836,945,023 bytes (798.2 MiB), HEVC + AC3 |

Three alternating rounds. Every run exited 0 with 0 ERR and 0 WRN. Buffered runs produced byte-identical validator output against the stock unbuffered binary.

## Results

| Build | Round 1 | Round 2 | Round 3 | Median | Mean | Versus unbuffered |
| --- | --- | --- | --- | --- | --- | --- |
| `unbuffered` (stock `289c47e`) | 19,230 ms | 17,142 ms | 18,109 ms | 18.11 s | 18.16 s | baseline |
| `buffered-4k` (`SFLAG_BUFFERED`, 4 KiB seek-safe `BufStream`) | 15,173 ms | 15,063 ms | 15,109 ms | 15.11 s | 15.12 s | -16.6% |
| `buffered-64k` (`SFLAG_BUFFERED`, 64 KiB seek-safe `BufStream`) | 15,187 ms | 15,109 ms | 15,071 ms | 15.11 s | 15.12 s | -16.6% |

The 4 KiB and 64 KiB seek-safe buffers landed on the same median. A larger buffer did not improve this file on NTFS.

## Decision

Phase 0 keeps `Apps/MKVTemper/Vendor/mkvalidator` stock unbuffered at `289c47e`.

That choice keeps zero upstream divergence and identical diagnostics. The 16.6% NTFS saving is real on this host, and macOS APFS read-only buffering is not measured yet. Windows NTFS syscall overhead is higher than APFS, so the NTFS delta is not a reason to fork the validator before an APFS measurement exists.

`mkclean` 0.9.0 stays unbuffered as well.
