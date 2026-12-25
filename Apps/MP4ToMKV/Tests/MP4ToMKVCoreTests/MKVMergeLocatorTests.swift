import XCTest
@testable import MP4ToMKVCore

final class MKVMergeLocatorTests: XCTestCase {
    func testSearchOrderIsHomebrewThenApplicationThenPath() {
        var seen: [String] = []
        let found = MKVMergeLocator.locate(
            executableExists: { path in
                seen.append(path)
                return path == "/usr/bin/mkvmerge"
            },
            applications: ["Other.app", "MKVToolNix.app", "MKVToolNix-2.app"],
            searchPath: "/usr/bin:/usr/local/sbin"
        )
        XCTAssertEqual(found, "/usr/bin/mkvmerge")
        XCTAssertEqual(
            seen,
            [
                "/opt/homebrew/bin/mkvmerge",
                "/usr/local/bin/mkvmerge",
                "/Applications/MKVToolNix.app/Contents/MacOS/mkvmerge",
                "/Applications/MKVToolNix-2.app/Contents/MacOS/mkvmerge",
                "/usr/bin/mkvmerge",
            ]
        )
    }

    func testHomebrewHitStopsTheSearch() {
        let found = MKVMergeLocator.locate(
            executableExists: { $0 == "/opt/homebrew/bin/mkvmerge" },
            applications: ["MKVToolNix.app"],
            searchPath: "/usr/bin"
        )
        XCTAssertEqual(found, "/opt/homebrew/bin/mkvmerge")
    }

    func testMissingToolReturnsNil() {
        let found = MKVMergeLocator.locate(
            executableExists: { _ in false },
            applications: ["MKVToolNix.app"],
            searchPath: "/usr/bin"
        )
        XCTAssertNil(found)
    }

    func testFFmpegToolsSearchHomebrewThenApplicationThenPath() {
        var seen: [String] = []
        let found = MKVMergeLocator.FFmpegToolLocator.locate(
            "ffprobe",
            executableExists: { path in
                seen.append(path)
                return path == "/usr/bin/ffprobe"
            },
            applications: ["Other.app", "FFmpeg.app"],
            searchPath: "/usr/bin"
        )
        XCTAssertEqual(found, "/usr/bin/ffprobe")
        XCTAssertEqual(
            seen,
            [
                "/opt/homebrew/bin/ffprobe",
                "/usr/local/bin/ffprobe",
                "/Applications/FFmpeg.app/Contents/MacOS/ffprobe",
                "/usr/bin/ffprobe"
            ]
        )
    }

    func testBundledFFmpegToolIsPreferredOverInstalledCopy() {
        var installedLookupCalled = false
        let found = MKVMergeLocator.FFmpegToolLocator.locate(
            "ffmpeg",
            bundledToolsDirectory: "/Bundle/Contents/Resources/Tools",
            executableExists: { $0 == "/Bundle/Contents/Resources/Tools/ffmpeg" },
            installedExecutable: {
                installedLookupCalled = true
                return "/usr/local/bin/ffmpeg"
            }
        )

        XCTAssertEqual(found, "/Bundle/Contents/Resources/Tools/ffmpeg")
        XCTAssertFalse(installedLookupCalled)
    }

    func testInstalledFFmpegToolIsFallbackWhenBundledCopyIsMissing() {
        let found = MKVMergeLocator.FFmpegToolLocator.locate(
            "ffprobe",
            bundledToolsDirectory: "/Bundle/Contents/Resources/Tools",
            executableExists: { _ in false },
            installedExecutable: { "/opt/homebrew/bin/ffprobe" }
        )

        XCTAssertEqual(found, "/opt/homebrew/bin/ffprobe")
    }

    func testMissingBundledAndInstalledFFmpegToolsReturnsNil() {
        let found = MKVMergeLocator.FFmpegToolLocator.locate(
            "ffprobe",
            bundledToolsDirectory: "/Bundle/Contents/Resources/Tools",
            executableExists: { _ in false },
            installedExecutable: { nil }
        )

        XCTAssertNil(found)
    }
}
