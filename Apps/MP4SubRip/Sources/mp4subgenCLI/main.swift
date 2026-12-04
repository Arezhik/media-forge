import Foundation
import MP4SubRipCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

do {
    switch try MP4SubGenCommand.parse(CommandLine.arguments) {
    case .help:
        print(MP4SubGenCommand.helpText)
    case let .generate(options):
        try MP4SubGen.write(options)
        print(options.outputPath)
    }
} catch let error as MP4SubGenError {
    var message = "mp4subgen: \(error.description)\n"
    if case .usage = error {
        message += MP4SubGenCommand.helpText + "\n"
    }
    FileHandle.standardError.write(Data(message.utf8))
    exit(error.exitCode)
} catch {
    FileHandle.standardError.write(Data("mp4subgen: \(error.localizedDescription)\n".utf8))
    exit(1)
}
