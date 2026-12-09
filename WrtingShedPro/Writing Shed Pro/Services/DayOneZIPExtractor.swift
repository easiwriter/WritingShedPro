import Foundation
import Compression

enum DayOneZIPExtractor {
    private struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    static func extractArchive(at archiveURL: URL) throws -> URL {
        let data = try Data(contentsOf: archiveURL)
        let entries = try centralDirectoryEntries(in: data)
        guard !entries.isEmpty else { throw DayOneImportError.unsupportedArchive }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("DayOneImport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        do {
            for entry in entries {
                try extract(entry, from: data, to: destination)
            }
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    private static func centralDirectoryEntries(in data: Data) throws -> [Entry] {
        guard let endOffset = findSignature(0x06054B50, in: data, searchingBackwardFrom: data.count - 4),
              let entryCount = data.uint16(at: endOffset + 10),
              let directoryOffset = data.uint32(at: endOffset + 16) else {
            throw DayOneImportError.unsupportedArchive
        }

        var entries: [Entry] = []
        var offset = Int(directoryOffset)
        for _ in 0..<Int(entryCount) {
            guard data.uint32(at: offset) == 0x02014B50,
                  let compressionMethod = data.uint16(at: offset + 10),
                  let compressedSize32 = data.uint32(at: offset + 20),
                  let uncompressedSize32 = data.uint32(at: offset + 24),
                  let nameLength = data.uint16(at: offset + 28),
                  let extraLength = data.uint16(at: offset + 30),
                  let commentLength = data.uint16(at: offset + 32),
                  let localHeaderOffset32 = data.uint32(at: offset + 42) else {
                throw DayOneImportError.unsupportedArchive
            }

            let nameStart = offset + 46
            let nameEnd = nameStart + Int(nameLength)
            let extraEnd = nameEnd + Int(extraLength)
            guard extraEnd <= data.count,
                  let name = String(data: data[nameStart..<nameEnd], encoding: .utf8) else {
                throw DayOneImportError.unsupportedArchive
            }

            var compressedSize = UInt64(compressedSize32)
            var uncompressedSize = UInt64(uncompressedSize32)
            var localHeaderOffset = UInt64(localHeaderOffset32)
            if compressedSize32 == UInt32.max ||
                uncompressedSize32 == UInt32.max ||
                localHeaderOffset32 == UInt32.max {
                var extraOffset = nameEnd
                while extraOffset + 4 <= extraEnd {
                    guard let headerID = data.uint16(at: extraOffset),
                          let fieldLength = data.uint16(at: extraOffset + 2) else {
                        throw DayOneImportError.unsupportedArchive
                    }
                    let fieldStart = extraOffset + 4
                    let fieldEnd = fieldStart + Int(fieldLength)
                    guard fieldEnd <= extraEnd else {
                        throw DayOneImportError.unsupportedArchive
                    }

                    if headerID == 0x0001 {
                        var valueOffset = fieldStart
                        if uncompressedSize32 == UInt32.max {
                            guard let value = data.uint64(at: valueOffset) else {
                                throw DayOneImportError.unsupportedArchive
                            }
                            uncompressedSize = value
                            valueOffset += 8
                        }
                        if compressedSize32 == UInt32.max {
                            guard let value = data.uint64(at: valueOffset) else {
                                throw DayOneImportError.unsupportedArchive
                            }
                            compressedSize = value
                            valueOffset += 8
                        }
                        if localHeaderOffset32 == UInt32.max {
                            guard let value = data.uint64(at: valueOffset) else {
                                throw DayOneImportError.unsupportedArchive
                            }
                            localHeaderOffset = value
                        }
                        break
                    }
                    extraOffset = fieldEnd
                }
            }

            guard let compressedSize = Int(exactly: compressedSize),
                  let uncompressedSize = Int(exactly: uncompressedSize),
                  let localHeaderOffset = Int(exactly: localHeaderOffset) else {
                throw DayOneImportError.unsupportedArchive
            }
            entries.append(
                Entry(
                    name: name,
                    compressionMethod: compressionMethod,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localHeaderOffset
                )
            )
            offset = extraEnd + Int(commentLength)
        }
        return entries
    }

    private static func extract(_ entry: Entry, from archive: Data, to destination: URL) throws {
        let components = entry.name.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty,
              !entry.name.hasPrefix("/"),
              !components.contains("..") else {
            throw DayOneImportError.unsupportedArchive
        }
        let outputURL = components.reduce(destination) { partial, component in
            partial.appendingPathComponent(String(component))
        }

        if entry.name.hasSuffix("/") {
            try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
            return
        }

        let headerOffset = entry.localHeaderOffset
        guard archive.uint32(at: headerOffset) == 0x04034B50,
              let nameLength = archive.uint16(at: headerOffset + 26),
              let extraLength = archive.uint16(at: headerOffset + 28) else {
            throw DayOneImportError.unsupportedArchive
        }
        let dataStart = headerOffset + 30 + Int(nameLength) + Int(extraLength)
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= 0, dataEnd <= archive.count else {
            throw DayOneImportError.unsupportedArchive
        }

        let compressed = Data(archive[dataStart..<dataEnd])
        let output: Data
        switch entry.compressionMethod {
        case 0:
            output = compressed
        case 8:
            output = try inflate(compressed, expectedSize: entry.uncompressedSize)
        default:
            throw DayOneImportError.unsupportedArchive
        }

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try output.write(to: outputURL, options: .atomic)
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        var output = Data(count: expectedSize)
        let decodedSize = output.withUnsafeMutableBytes { outputBuffer in
            data.withUnsafeBytes { inputBuffer in
                compression_decode_buffer(
                    outputBuffer.bindMemory(to: UInt8.self).baseAddress!,
                    expectedSize,
                    inputBuffer.bindMemory(to: UInt8.self).baseAddress!,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedSize == expectedSize else {
            throw DayOneImportError.unsupportedArchive
        }
        return output
    }

    private static func findSignature(_ signature: UInt32, in data: Data, searchingBackwardFrom start: Int) -> Int? {
        guard data.count >= 4 else { return nil }
        let lowerBound = max(0, data.count - 65_557)
        var offset = min(start, data.count - 4)
        while offset >= lowerBound {
            if data.uint32(at: offset) == signature {
                return offset
            }
            offset -= 1
        }
        return nil
    }
}

private extension Data {
    func uint16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return self[offset..<offset + 2].enumerated().reduce(0) { result, item in
            result | UInt16(item.element) << (item.offset * 8)
        }
    }

    func uint32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return self[offset..<offset + 4].enumerated().reduce(0) { result, item in
            result | UInt32(item.element) << (item.offset * 8)
        }
    }

    func uint64(at offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= count else { return nil }
        return self[offset..<offset + 8].enumerated().reduce(0) { result, item in
            result | UInt64(item.element) << (item.offset * 8)
        }
    }
}
