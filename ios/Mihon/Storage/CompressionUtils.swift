import Foundation
import Compression

enum CompressionUtils {
    static func rawInflate(_ data: Data, expectedSize: Int? = nil) -> Data? {
        guard !data.isEmpty else { return Data() }
        var capacity = max(expectedSize ?? (data.count * 4), 4096)
        let maxCapacity = 256 * 1024 * 1024 // 256 MB safety ceiling

        while capacity <= maxCapacity {
            let decoded: Data? = data.withUnsafeBytes { rawBuf in
                guard let srcPtr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return nil
                }
                let dstPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
                defer { dstPtr.deallocate() }

                let written = compression_decode_buffer(
                    dstPtr,
                    capacity,
                    srcPtr,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
                if written == 0 || written == capacity {
                    return nil
                }
                return Data(bytes: dstPtr, count: written)
            }

            if let result = decoded {
                return result
            }
            capacity *= 2
        }
        return nil
    }

    static func rawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let capacity = max(data.count + (data.count / 2) + 1024, 4096)
        return data.withUnsafeBytes { rawBuf in
            guard let srcPtr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return nil
            }
            let dstPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
            defer { dstPtr.deallocate() }

            let written = compression_encode_buffer(
                dstPtr,
                capacity,
                srcPtr,
                data.count,
                nil,
                COMPRESSION_ZLIB
            )
            guard written > 0 else { return nil }
            return Data(bytes: dstPtr, count: written)
        }
    }

    static func gzipDecompress(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 18,
              bytes[0] == 0x1F,
              bytes[1] == 0x8B,
              bytes[2] == 0x08 else {
            return nil
        }

        let flags = bytes[3]
        var offset = 10

        // FEXTRA
        if (flags & 0x04) != 0 {
            guard offset + 2 <= bytes.count else { return nil }
            let xlen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + xlen
        }
        // FNAME
        if (flags & 0x08) != 0 {
            while offset < bytes.count && bytes[offset] != 0 {
                offset += 1
            }
            offset += 1
        }
        // FCOMMENT
        if (flags & 0x10) != 0 {
            while offset < bytes.count && bytes[offset] != 0 {
                offset += 1
            }
            offset += 1
        }
        // FHCRC
        if (flags & 0x02) != 0 {
            offset += 2
        }

        guard offset <= bytes.count - 8 else { return nil }
        let trailerOffset = bytes.count - 4
        let isize = Int(bytes[trailerOffset])
            | (Int(bytes[trailerOffset + 1]) << 8)
            | (Int(bytes[trailerOffset + 2]) << 16)
            | (Int(bytes[trailerOffset + 3]) << 24)

        let payload = data.subdata(in: offset..<(bytes.count - 8))
        let hint = isize > 0 ? isize + 64 : payload.count * 4
        return rawInflate(payload, expectedSize: hint)
    }

    static func gzipCompress(_ data: Data) -> Data? {
        guard let deflated = rawDeflate(data) else { return nil }
        var out = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
        out.append(deflated)

        let crc = crc32(data)
        var crcLE = crc.littleEndian
        withUnsafeBytes(of: &crcLE) { out.append(contentsOf: $0) }

        var sizeLE = UInt32(truncatingIfNeeded: data.count).littleEndian
        withUnsafeBytes(of: &sizeLE) { out.append(contentsOf: $0) }
        return out
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ crcTable[idx]
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = 0xEDB8_8320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()
}
