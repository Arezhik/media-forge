import Foundation
import PGSGen

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

do {
    switch try PGSGenCommand.parse(CommandLine.arguments) {
    case .help:
        print(PGSGenCommand.helpText)
    case let .generate(options):
        try PGSGen.write(options)
    }
} catch let error as PGSGenError {
    FileHandle.standardError.write(Data("pgsgen: \(error.description)\n".utf8))
    exit(error.exitCode)
} catch {
    FileHandle.standardError.write(Data("pgsgen: \(error.localizedDescription)\n".utf8))
    exit(1)
}
