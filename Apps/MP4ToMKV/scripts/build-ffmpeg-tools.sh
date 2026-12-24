#!/bin/bash
set -euo pipefail

readonly FFmpegTag="n9.1"
readonly FFmpegCommit="74e4393595cf2b5857f0da925c4e0dd74ea306e5"
readonly FFmpegRepository="https://github.com/FFmpeg/FFmpeg.git"
readonly ConfigurationID="lgpl-c608-srt-x86_64-macos-10.14-v1"
readonly SourceDirectory="$DERIVED_FILE_DIR/ffmpeg-${FFmpegTag}-source"
readonly BuildMarker="$SourceDirectory/.mp4tomkv-build"
readonly ResourcesDirectory="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
readonly ToolsDirectory="$ResourcesDirectory/Tools"
readonly LicensesDirectory="$ResourcesDirectory/Licenses"

if [[ ! -d "$SourceDirectory/.git" ]]; then
    git clone --quiet --depth 1 --single-branch --branch "$FFmpegTag" \
        "$FFmpegRepository" "$SourceDirectory"
fi

actual_commit="$(git -C "$SourceDirectory" rev-parse HEAD)"
if [[ "$actual_commit" != "$FFmpegCommit" ]]; then
    echo "Expected FFmpeg $FFmpegTag commit $FFmpegCommit, found $actual_commit." >&2
    exit 1
fi

expected_marker="$FFmpegTag $FFmpegCommit $ConfigurationID"
if [[ ! -x "$SourceDirectory/ffmpeg" || ! -x "$SourceDirectory/ffprobe" || \
      ! -f "$BuildMarker" || "$(cat "$BuildMarker")" != "$expected_marker" ]]; then
    if [[ -f "$SourceDirectory/ffbuild/config.mak" ]]; then
        make -C "$SourceDirectory" distclean
    fi

    sdkroot="$(xcrun --sdk macosx --show-sdk-path)"
    flags="-arch x86_64 -mmacosx-version-min=10.14 -isysroot $sdkroot"
    (
        cd "$SourceDirectory"
        ./configure \
            --arch=x86_64 \
            --target-os=darwin \
            --enable-cross-compile \
            --cc="$(xcrun --find clang)" \
            --sysroot="$sdkroot" \
            --extra-cflags="$flags" \
            --extra-ldflags="$flags" \
            --disable-autodetect \
            --disable-everything \
            --disable-network \
            --disable-x86asm \
            --disable-avdevice \
            --disable-doc \
            --disable-debug \
            --enable-ffmpeg \
            --enable-ffprobe \
            --enable-demuxer=mov \
            --enable-decoder=ccaption \
            --enable-encoder=srt \
            --enable-muxer=srt \
            --enable-protocol=file
        make -j"$(sysctl -n hw.ncpu)" ffmpeg ffprobe
        strip -x ffmpeg ffprobe
        printf '%s\n' "$expected_marker" > "$BuildMarker"
    )
fi

for tool in ffmpeg ffprobe; do
    binary="$SourceDirectory/$tool"
    if [[ ! -x "$binary" ]]; then
        echo "FFmpeg build did not produce executable $tool." >&2
        exit 1
    fi
    architectures="$(lipo -archs "$binary")"
    if [[ "$architectures" != "x86_64" ]]; then
        echo "Expected $tool to contain only x86_64; found: $architectures" >&2
        exit 1
    fi
done

license_output="$("$SourceDirectory/ffmpeg" -L 2>&1)"
if ! grep -q "GNU Lesser General Public" <<< "$license_output" || \
   ! grep -q "version 2.1 of the License" <<< "$license_output"; then
    echo "FFmpeg binary does not report the expected LGPL 2.1-or-later license." >&2
    printf '%s\n' "$license_output" >&2
    exit 1
fi
decoder_output="$("$SourceDirectory/ffmpeg" -decoders 2>&1)"
encoder_output="$("$SourceDirectory/ffmpeg" -encoders 2>&1)"
demuxer_output="$("$SourceDirectory/ffprobe" -demuxers 2>&1)"
protocol_output="$("$SourceDirectory/ffmpeg" -protocols 2>&1)"
if ! grep -q "cc_dec" <<< "$decoder_output" || \
   ! grep -q "srt" <<< "$encoder_output" || \
   ! grep -q "mov,mp4" <<< "$demuxer_output" || \
   ! grep -q "^  file$" <<< "$protocol_output"; then
    echo "FFmpeg tools are missing a required c608, MOV, SRT or file-protocol component." >&2
    exit 1
fi

mkdir -p "$ToolsDirectory" "$LicensesDirectory"
install -m 755 "$SourceDirectory/ffmpeg" "$ToolsDirectory/ffmpeg"
install -m 755 "$SourceDirectory/ffprobe" "$ToolsDirectory/ffprobe"
install -m 644 "$SourceDirectory/COPYING.LGPLv2.1" "$LicensesDirectory/COPYING.LGPLv2.1"
cat > "$LicensesDirectory/FFmpeg-BUILD-INFO.txt" <<EOF
FFmpeg and ffprobe bundled with MP4ToMKV

Source: FFmpeg Project, https://github.com/FFmpeg/FFmpeg
Version: FFmpeg 9.1
Tag: $FFmpegTag
Commit: $FFmpegCommit
License: LGPL 2.1 or later; configured without GPL or nonfree components.
Build: x86_64, macOS 10.14 minimum; ccaption decoder, MOV demuxer,
       SRT encoder/muxer and local-file protocol only.
License text: COPYING.LGPLv2.1
EOF

echo "Bundled FFmpeg $FFmpegTag ($FFmpegCommit), LGPL 2.1-or-later"
ls -lh "$ToolsDirectory/ffmpeg" "$ToolsDirectory/ffprobe" "$LicensesDirectory/COPYING.LGPLv2.1"
