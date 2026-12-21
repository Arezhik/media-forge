# Zero ERR / zero WRN gate

Host: CENCOM. Copies only. Originals were left untouched.

Tools:

- `mkvalidator` at `Arezhik/foundation-source-poc` commit `289c47e`
- `mkclean` 0.9.0
- `mkvmerge` v96.0

Route A is `mkclean --optimize` alone. Route B is `mkvmerge`, then a finishing `mkclean --optimize`. The finishing pass is what places Cues at the front (web-optimized).

## 1. test800.mkv

| | |
| --- | --- |
| Size | 836,945,023 bytes |
| Already | `mkclean 0.9.0 o` (web-optimized) |
| `mkvalidator` before | exit 0, 0 ERR, 0 WRN |

This file is the clean baseline. No repair route was required.

## 2. test-clip.mkv

| | |
| --- | --- |
| Size | 36,592,870 bytes |
| `mkvalidator` before | exit 0, 0 ERR, 0 WRN |
| Route A (`mkclean --optimize`) | exit 0, 0 ERR, 0 WRN |
| Route B step 1 (`mkvmerge`) | exit 0, 1 `WRN0D0` (5,259 byte void) |
| Route B step 2 (`mkvmerge` + `mkclean --optimize`) | exit 0, 0 ERR, 0 WRN, Cues-at-front web-optimized |

The clip was already clean. Route B step 1 introduced a void warning, and the finishing `mkclean --optimize` cleared it.

## 3. Dr. Chris Knobbe - 'Diseases of Civilization Are Seed Oil Excesses the Unifying Mechanism_' - 1080p.mp4.mkv

| | |
| --- | --- |
| Size | 216,596,182 bytes |
| `mkvalidator` before | exit `-2` (non-zero ERR) |
| Route A (`mkclean --optimize` alone) | `mkclean` exit 0. `mkvalidator` exit 0 (ERR resolved). **156 `WRN0C0` warnings remained**: `First Block for video track #1 in Cluster at ... is not a keyframe` |
| Route B step 1 (`mkvmerge`) | exit 0. All 156 `WRN0C0` warnings were eliminated. 1 `WRN0D0` remained (5,142 byte void) |
| Route B step 2 (`mkvmerge` + finishing `mkclean --optimize`) | `mkclean` exit 0. `mkvalidator` exit 0. **0 ERR, 0 WRN, Cues-at-front web-optimized** |

## mkclean 0.9.0 Matroska v4 skipped-element notices

`mkclean` 0.9.0 writes the Matroska v2 profile. Elements that belong to later Matroska revisions are reported as skipped (`not part of profile 'matroska v2'`) and are not failures from `mkvalidator`. The notices seen on these files are:

- `Colour`
- `Primaries`
- `TransferCharacteristics`
- `MatrixCoefficients`
- `Range`
- `ChromaSitingHorz` / `ChromaSitingVert`
- `FieldOrder`
- `LanguageIETF`
- `ChapLanguageIETF`
- `CodecDelay`
- `SeekPreRoll`

Those lines are profile skips from `mkclean`. They are separate from `mkvalidator` ERR and WRN codes. A file can be 0 ERR / 0 WRN and still have printed these skips while `mkclean` rewrote the container.

## Why Route B is required for cluster and keyframe realignment

`WRN0C0` means the first video block in a cluster is not a keyframe. `mkclean --optimize` cleans the EBML layout and moves Cues to the front. It does not rebuild cluster boundaries, so the same `WRN0C0` set remains after Route A. On the Knobbe file that was 156 warnings after the ERR itself was gone.

`mkvmerge` remuxes the tracks and starts each cluster on a keyframe. That pass removed every `WRN0C0`. It left a short void (`WRN0D0`: 5,259 bytes on `test-clip.mkv`, 5,142 bytes on the Knobbe file).

The finishing `mkclean --optimize` removes that void and writes Cues at the front. Together, Route B is the path that reaches 0 ERR, 0 WRN, and a web-optimized file when the source clusters are not keyframe-aligned. Route A is enough only when `mkvalidator` is already free of `WRN0C0`.
