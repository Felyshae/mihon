import Foundation

struct ZipEntryInfo: Hashable {
    let name: String
    let compressionMethod: UInt16
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
}

enum ZipArchiveReader {
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "avif"
    ]

    static func listImageEntries(at fileURL: URL) -> [ZipEntryInfo] {
        guard let all = try? parseCentralDirectory(at: fileURL) else { return [] }
        return all.filter { entry in
            let lower = entry.name.lowercased()
            if lower.hasPrefix("__macosx/") || lower.hasSuffix("/") { return false }
            let lastComponent = (entry.name as NSString).lastPathComponent
            if lastComponent.hasPrefix(".") { return false }
            let ext = (lastComponent as NSString).pathExtension.lowercased()
            return imageExtensions.contains(ext) && entry.uncompressedSize > 0
        }.sorted { lhs, rhs in
            lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func extractEntryData(at fileURL: URL, entryName: String) -> Data? {
        guard let entries = try? parseCentralDirectory(at: fileURL),
              let entry = entries.first(where: { $0.name == entryName }) else {
            return nil
        }
        return extract(entry: entry, from: fileURL)
    }

    static func extractFirstImageData(at fileURL: URL) -> Data? {
        let images = listImageEntries(at: fileURL)
        guard let first = images.first else { return nil }
        return extract(entry: first, from: fileURL)
    }

    static func extract(entry: ZipEntryInfo, from fileURL: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: UInt64(entry.localHeaderOffset))
            guard let header = try handle.read(upToCount: 30), header.count == 30 else {
                return nil
            }
            let sig = readUInt32LE(header, at: 0)
            guard sig == 0x0403_4B50 else { return nil }

            let nameLen = Int(readUInt16LE(header, at: 26))
            let extraLen = Int(readUInt16LE(header, at: 28))
            let dataOffset = UInt64(entry.localHeaderOffset + 30 + nameLen + extraLen)

            try handle.seek(toOffset: dataOffset)
            guard let rawData = try handle.read(upToCount: entry.compressedSize),
                  rawData.count == entry.compressedSize else {
                return nil
            }

            switch entry.compressionMethod {
            case 0:
                return rawData
            case 8:
                return CompressionUtils.rawInflate(rawData, expectedSize: entry.uncompressedSize + 64)
            default:
                return nil
            }
        } catch {
            return nil
        }
    }

    private static func parseCentralDirectory(at fileURL: URL) throws -> [ZipEntryInfo] {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        let fileSize = Int(try handle.seekToEnd())
        guard fileSize >= 22 else { return [] }

        let tailLength = min(fileSize, 65_557)
        let tailStart = fileSize - tailLength
        try handle.seek(toOffset: UInt64(tailStart))
        guard let tail = try handle.read(upToCount: tailLength) else { return [] }
        let tailBytes = [UInt8](tail)

        var eocdPos: Int?
        var idx = tailBytes.count - 22
        while idx >= 0 {
            if tailBytes[idx] == 0x50,
               tailBytes[idx + 1] == 0x4B,
               tailBytes[idx + 2] == 0x05,
               tailBytes[idx + 3] == 0x06 {
                eocdPos = idx
                break
            }
            idx -= 1
        }

        guard let eocd = eocdPos else { return [] }
        let entryCount = Int(readUInt16LE(tail, at: eocd + 10))
        let cdSize = Int(readUInt32LE(tail, at: eocd + 12))
        let cdOffset = Int(readUInt32LE(tail, at: eocd + 16))

        guard cdOffset >= 0, cdSize > 0, cdOffset + cdSize <= fileSize else { return [] }

        try handle.seek(toOffset: UInt64(cdOffset))
        guard let cdData = try handle.read(upToCount: cdSize) else { return [] }

        var results: [ZipEntryInfo] = []
        results.reserveCapacity(entryCount)

        var cursor = 0
        while cursor + 46 <= cdData.count {
            let sig = readUInt32LE(cdData, at: cursor)
            guard sig == 0x0201_4B50 else { break }

            let method = readUInt16LE(cdData, at: cursor + 10)
            let compSize = Int(readUInt32LE(cdData, at: cursor + 20))
            let uncompSize = Int(readUInt32LE(cdData, at: cursor + 24))
            let nameLen = Int(readUInt16LE(cdData, at: cursor + 28))
            let extraLen = Int(readUInt16LE(cdData, at: cursor + 30))
            let commentLen = Int(readUInt16LE(cdData, at: cursor + 32))
            let localOffset = Int(readUInt32LE(cdData, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= cdData.count else { break }

            let nameSlice = cdData.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameSlice, encoding: .utf8)
                ?? String(data: nameSlice, encoding: .isoLatin1)
                ?? "page_\(results.count)"

            results.append(
                ZipEntryInfo(
                    name: name,
                    compressionMethod: method,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset
                )
            )
            cursor = nameEnd + extraLen + commentLen
        }
        return results
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
