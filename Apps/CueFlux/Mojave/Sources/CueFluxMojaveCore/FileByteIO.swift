import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// File reads that stay on the macOS 10.14 FileHandle API.
/// `read(upToCount:)` and `seek(toOffset:)` need macOS 10.15.4.
enum FileByteIO {
    static func readUpTo(_ count: Int, from handle: FileHandle) throws -> Data {
        if count <= 0 { return Data() }
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            return try handle.read(upToCount: count) ?? Data()
        }
        return try posixRead(count, descriptor: handle.fileDescriptor)
        #else
        return try handle.read(upToCount: count) ?? Data()
        #endif
    }

    static func readToEnd(_ handle: FileHandle) throws -> Data {
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            return try handle.readToEnd() ?? Data()
        }
        var all = Data()
        while true {
            let chunk = try posixRead(64 * 1024, descriptor: handle.fileDescriptor)
            if chunk.isEmpty { break }
            all.append(chunk)
        }
        return all
        #else
        return try handle.readToEnd() ?? Data()
        #endif
    }

    static func seek(_ handle: FileHandle, toOffset offset: UInt64) throws {
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            try handle.seek(toOffset: offset)
            return
        }
        if lseek(handle.fileDescriptor, off_t(offset), SEEK_SET) < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        #else
        try handle.seek(toOffset: offset)
        #endif
    }

    static func seekToEnd(_ handle: FileHandle) throws -> UInt64 {
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            return try handle.seekToEnd()
        }
        let result = lseek(handle.fileDescriptor, 0, SEEK_END)
        if result < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return UInt64(result)
        #else
        return try handle.seekToEnd()
        #endif
    }

    static func write(_ data: Data, to handle: FileHandle) throws {
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            try handle.write(contentsOf: data)
            return
        }
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress, raw.count > 0 else { return }
            var written = 0
            while written < raw.count {
                let count = Darwin.write(handle.fileDescriptor, base.advanced(by: written), raw.count - written)
                if count < 0 {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                if count == 0 { break }
                written += count
            }
        }
        #else
        try handle.write(contentsOf: data)
        #endif
    }

    static func close(_ handle: FileHandle) {
        #if os(macOS)
        if #available(macOS 10.15.4, *) {
            try? handle.close()
            return
        }
        Darwin.close(handle.fileDescriptor)
        #else
        try? handle.close()
        #endif
    }

    #if os(macOS)
    private static func posixRead(_ count: Int, descriptor: Int32) throws -> Data {
        var data = Data(count: count)
        let readCount = data.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            return Darwin.read(descriptor, base, count)
        }
        if readCount < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        if readCount == 0 { return Data() }
        return data.prefix(readCount)
    }
    #endif
}
