import Foundation

struct TachibkSnapshot {
    var mangas: [Manga]
    var chaptersByMangaId: [String: [Chapter]]
    var categories: [MangaCategory]
    var history: [HistoryEntry]
    var sourceNames: [Int64: String]
}

enum TachibkCodec {
    static let mangaDexNumericId: Int64 = 2499283573021220255

    // MARK: - Export .tachibk (GZIP + Mihon Protobuf)

    static func encodeBackup(
        mangas: [Manga],
        chaptersByMangaId: [String: [Chapter]],
        categories: [MangaCategory]
    ) -> Data? {
        var root = ProtoWriter()

        for manga in mangas where manga.inLibrary {
            let chapters = chaptersByMangaId[manga.id] ?? []
            let mangaBytes = encodeBackupManga(manga, chapters: chapters)
            root.writeBytes(tag: 1, mangaBytes)
        }

        for cat in categories {
            var cw = ProtoWriter()
            cw.writeString(tag: 1, cat.name)
            cw.writeVarint(tag: 2, UInt64(max(0, cat.order)))
            cw.writeVarint(tag: 3, UInt64(bitPattern: cat.id))
            root.writeBytes(tag: 2, cw.data)
        }

        // BackupSource @ProtoNumber(101)
        var sw = ProtoWriter()
        sw.writeString(tag: 1, "MangaDex")
        sw.writeVarint(tag: 2, UInt64(bitPattern: mangaDexNumericId))
        root.writeBytes(tag: 101, sw.data)

        return CompressionUtils.gzipCompress(root.data)
    }

    private static func encodeBackupManga(_ manga: Manga, chapters: [Chapter]) -> Data {
        var w = ProtoWriter()
        let numSrc = manga.numericSourceId != 0 ? manga.numericSourceId : mangaDexNumericId
        w.writeVarint(tag: 1, UInt64(bitPattern: numSrc))
        w.writeString(tag: 2, manga.remoteUrl)
        w.writeString(tag: 3, manga.title)
        if let artist = manga.artist, !artist.isEmpty { w.writeString(tag: 4, artist) }
        if let author = manga.author, !author.isEmpty { w.writeString(tag: 5, author) }
        if let desc = manga.synopsis, !desc.isEmpty { w.writeString(tag: 6, desc) }
        for g in manga.genres {
            w.writeString(tag: 7, g)
        }
        w.writeVarint(tag: 8, UInt64(manga.status.rawValue))
        if let thumb = manga.thumbnailUrl, !thumb.isEmpty { w.writeString(tag: 9, thumb) }
        if let added = manga.dateAdded {
            w.writeVarint(tag: 13, UInt64(max(0, Int64(added.timeIntervalSince1970 * 1000))))
        }
        for ch in chapters {
            w.writeBytes(tag: 16, encodeBackupChapter(ch))
        }
        for catId in manga.categoryIds {
            w.writeVarint(tag: 17, UInt64(bitPattern: catId))
        }
        w.writeVarint(tag: 100, manga.inLibrary ? 1 : 0)
        if !manga.notes.isEmpty {
            w.writeString(tag: 110, manga.notes)
        }
        w.writeVarint(tag: 111, 1)
        return w.data
    }

    private static func encodeBackupChapter(_ ch: Chapter) -> Data {
        var w = ProtoWriter()
        w.writeString(tag: 1, ch.remoteUrl)
        w.writeString(tag: 2, ch.name)
        if let scan = ch.scanlator, !scan.isEmpty { w.writeString(tag: 3, scan) }
        if ch.read { w.writeVarint(tag: 4, 1) }
        if ch.bookmark { w.writeVarint(tag: 5, 1) }
        if ch.lastPageRead > 0 { w.writeVarint(tag: 6, UInt64(ch.lastPageRead)) }
        w.writeVarint(tag: 7, UInt64(max(0, Int64(ch.dateFetch.timeIntervalSince1970 * 1000))))
        if let uploaded = ch.dateUpload {
            w.writeVarint(tag: 8, UInt64(max(0, Int64(uploaded.timeIntervalSince1970 * 1000))))
        }
        w.writeFloat(tag: 9, Float(ch.chapterNumber))
        w.writeVarint(tag: 10, UInt64(max(0, ch.sourceOrder)))
        if let vol = ch.volume, !vol.isEmpty { w.writeString(tag: 14, vol) }
        if let lang = ch.language, !lang.isEmpty { w.writeString(tag: 17, lang) }
        return w.data
    }

    // MARK: - Import .tachibk / .proto.gz

    static func decodeBackup(_ rawFileData: Data) -> TachibkSnapshot? {
        let protoData = CompressionUtils.gzipDecompress(rawFileData) ?? rawFileData
        guard !protoData.isEmpty else { return nil }

        var reader = ProtoReader(data: protoData)
        var rawMangas: [Data] = []
        var categories: [MangaCategory] = []
        var sourceNames: [Int64: String] = [:]

        while let field = reader.nextField() {
            switch (field.tag, field.value) {
            case (1, .bytes(let b)):
                rawMangas.append(b)
            case (2, .bytes(let b)):
                if let cat = decodeCategory(b, fallbackIndex: categories.count) {
                    categories.append(cat)
                }
            case (101, .bytes(let b)):
                if let src = decodeSource(b) {
                    sourceNames[src.0] = src.1
                }
            default:
                break
            }
        }

        guard !rawMangas.isEmpty || !categories.isEmpty else { return nil }

        var mangas: [Manga] = []
        var chaptersByMangaId: [String: [Chapter]] = [:]
        var history: [HistoryEntry] = []

        for mData in rawMangas {
            let parsed = decodeManga(mData, sourceNames: sourceNames)
            mangas.append(parsed.manga)
            chaptersByMangaId[parsed.manga.id] = parsed.chapters
            history.append(contentsOf: parsed.history)
        }

        return TachibkSnapshot(
            mangas: mangas,
            chaptersByMangaId: chaptersByMangaId,
            categories: categories,
            history: history,
            sourceNames: sourceNames
        )
    }

    private static func decodeCategory(_ data: Data, fallbackIndex: Int) -> MangaCategory? {
        var r = ProtoReader(data: data)
        var name = ""
        var order = fallbackIndex
        var id: Int64 = Int64(fallbackIndex + 1)
        while let f = r.nextField() {
            switch (f.tag, f.value) {
            case (1, .bytes(let b)):
                name = String(data: b, encoding: .utf8) ?? ""
            case (2, .varint(let v)):
                order = Int(truncatingIfNeeded: v)
            case (3, .varint(let v)):
                id = Int64(bitPattern: v)
            default:
                break
            }
        }
        guard !name.isEmpty else { return nil }
        return MangaCategory(id: id, name: name, order: order)
    }

    private static func decodeSource(_ data: Data) -> (Int64, String)? {
        var r = ProtoReader(data: data)
        var name = ""
        var sourceId: Int64 = 0
        while let f = r.nextField() {
            switch (f.tag, f.value) {
            case (1, .bytes(let b)):
                name = String(data: b, encoding: .utf8) ?? ""
            case (2, .varint(let v)):
                sourceId = Int64(bitPattern: v)
            default:
                break
            }
        }
        guard sourceId != 0 else { return nil }
        return (sourceId, name)
    }

    private static func decodeManga(
        _ data: Data,
        sourceNames: [Int64: String]
    ) -> (manga: Manga, chapters: [Chapter], history: [HistoryEntry]) {
        var r = ProtoReader(data: data)
        var numericSource: Int64 = 0
        var url = ""
        var title = "Untitled"
        var artist: String?
        var author: String?
        var desc: String?
        var genres: [String] = []
        var statusCode = 0
        var thumb: String?
        var dateAddedMs: Int64 = 0
        var rawChapters: [Data] = []
        var categoryIds: [Int64] = []
        var favorite = true
        var rawHistory: [Data] = []
        var notes = ""

        while let f = r.nextField() {
            switch (f.tag, f.value) {
            case (1, .varint(let v)): numericSource = Int64(bitPattern: v)
            case (2, .bytes(let b)): url = String(data: b, encoding: .utf8) ?? ""
            case (3, .bytes(let b)): title = String(data: b, encoding: .utf8) ?? title
            case (4, .bytes(let b)): artist = String(data: b, encoding: .utf8)
            case (5, .bytes(let b)): author = String(data: b, encoding: .utf8)
            case (6, .bytes(let b)): desc = String(data: b, encoding: .utf8)
            case (7, .bytes(let b)):
                if let g = String(data: b, encoding: .utf8), !g.isEmpty { genres.append(g) }
            case (8, .varint(let v)): statusCode = Int(truncatingIfNeeded: v)
            case (9, .bytes(let b)): thumb = String(data: b, encoding: .utf8)
            case (13, .varint(let v)): dateAddedMs = Int64(bitPattern: v)
            case (16, .bytes(let b)): rawChapters.append(b)
            case (17, .varint(let v)): categoryIds.append(Int64(bitPattern: v))
            case (17, .bytes(let b)):
                var pr = ProtoReader(data: b)
                while let pv = pr.readRawVarint() {
                    categoryIds.append(Int64(bitPattern: pv))
                }
            case (100, .varint(let v)): favorite = (v != 0)
            case (104, .bytes(let b)): rawHistory.append(b)
            case (110, .bytes(let b)): notes = String(data: b, encoding: .utf8) ?? ""
            default: break
            }
        }

        let sourceName = (sourceNames[numericSource] ?? "").lowercased()
        let mappedSourceId: String
        if numericSource == mangaDexNumericId || sourceName.contains("mangadex") || url.contains("/manga/") {
            mappedSourceId = "mangadex"
        } else {
            mappedSourceId = "backup:\(numericSource)"
        }

        let cleanSlug = url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let mangaId = "\(mappedSourceId):\(cleanSlug.isEmpty ? UUID().uuidString : cleanSlug)"

        let manga = Manga(
            id: mangaId,
            sourceId: mappedSourceId,
            remoteUrl: url,
            title: title,
            author: author,
            artist: artist,
            synopsis: desc,
            genres: genres,
            status: MangaStatus(rawValue: statusCode) ?? .unknown,
            thumbnailUrl: thumb,
            inLibrary: favorite,
            dateAdded: dateAddedMs > 0 ? Date(timeIntervalSince1970: Double(dateAddedMs) / 1000.0) : Date(),
            lastUpdated: Date(),
            categoryIds: categoryIds,
            notes: notes,
            numericSourceId: numericSource
        )

        let chapters = rawChapters.enumerated().map { idx, chData in
            decodeChapter(chData, mangaId: mangaId, fallbackOrder: idx)
        }
        let chapterByUrl = Dictionary(chapters.map { ($0.remoteUrl, $0) }, uniquingKeysWith: { first, _ in first })

        var historyEntries: [HistoryEntry] = []
        for hData in rawHistory {
            var hr = ProtoReader(data: hData)
            var hUrl = ""
            var lastReadMs: Int64 = 0
            while let hf = hr.nextField() {
                switch (hf.tag, hf.value) {
                case (1, .bytes(let b)): hUrl = String(data: b, encoding: .utf8) ?? ""
                case (2, .varint(let v)): lastReadMs = Int64(bitPattern: v)
                default: break
                }
            }
            if let matched = chapterByUrl[hUrl], lastReadMs > 0 {
                historyEntries.append(
                    HistoryEntry(
                        id: "\(mangaId):\(matched.id)",
                        mangaId: mangaId,
                        chapterId: matched.id,
                        readAt: Date(timeIntervalSince1970: Double(lastReadMs) / 1000.0),
                        pageRead: matched.lastPageRead
                    )
                )
            }
        }

        return (manga, chapters, historyEntries)
    }

    private static func decodeChapter(_ data: Data, mangaId: String, fallbackOrder: Int) -> Chapter {
        var r = ProtoReader(data: data)
        var url = ""
        var name = "Chapter"
        var scanlator: String?
        var read = false
        var bookmark = false
        var lastPage = 0
        var dateFetchMs: Int64 = 0
        var dateUploadMs: Int64 = 0
        var chapNum: Double = -1
        var sourceOrder = fallbackOrder
        var volume: String?
        var language: String?

        while let f = r.nextField() {
            switch (f.tag, f.value) {
            case (1, .bytes(let b)): url = String(data: b, encoding: .utf8) ?? ""
            case (2, .bytes(let b)): name = String(data: b, encoding: .utf8) ?? name
            case (3, .bytes(let b)): scanlator = String(data: b, encoding: .utf8)
            case (4, .varint(let v)): read = (v != 0)
            case (5, .varint(let v)): bookmark = (v != 0)
            case (6, .varint(let v)): lastPage = Int(max(0, Int64(bitPattern: v)))
            case (7, .varint(let v)): dateFetchMs = Int64(bitPattern: v)
            case (8, .varint(let v)): dateUploadMs = Int64(bitPattern: v)
            case (9, .fixed32(let v)): chapNum = Double(Float(bitPattern: v))
            case (10, .varint(let v)): sourceOrder = Int(truncatingIfNeeded: v)
            case (14, .bytes(let b)): volume = String(data: b, encoding: .utf8)
            case (17, .bytes(let b)): language = String(data: b, encoding: .utf8)
            default: break
            }
        }

        let chId = "\(mangaId):ch:\(url.isEmpty ? "\(fallbackOrder)" : url)"
        return Chapter(
            id: chId,
            mangaId: mangaId,
            remoteUrl: url,
            name: name,
            chapterNumber: chapNum,
            volume: volume,
            scanlator: scanlator,
            language: language,
            dateUpload: dateUploadMs > 0 ? Date(timeIntervalSince1970: Double(dateUploadMs) / 1000.0) : nil,
            dateFetch: dateFetchMs > 0 ? Date(timeIntervalSince1970: Double(dateFetchMs) / 1000.0) : Date(),
            read: read,
            bookmark: bookmark,
            lastPageRead: lastPage,
            sourceOrder: sourceOrder
        )
    }
}

// MARK: - Minimal Wire-Format Protobuf Reader & Writer

private enum ProtoWireValue {
    case varint(UInt64)
    case fixed64(UInt64)
    case bytes(Data)
    case fixed32(UInt32)
}

private struct ProtoField {
    let tag: Int
    let value: ProtoWireValue
}

private struct ProtoReader {
    let bytes: [UInt8]
    var pos: Int = 0

    init(data: Data) {
        self.bytes = [UInt8](data)
    }

    mutating func readRawVarint() -> UInt64? {
        guard pos < bytes.count else { return nil }
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while pos < bytes.count && shift < 70 {
            let b = bytes[pos]
            pos += 1
            result |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 {
                return result
            }
            shift += 7
        }
        return nil
    }

    mutating func nextField() -> ProtoField? {
        guard let key = readRawVarint() else { return nil }
        let wireType = Int(key & 0x07)
        let tag = Int(key >> 3)
        guard tag > 0 else { return nil }

        switch wireType {
        case 0:
            guard let v = readRawVarint() else { return nil }
            return ProtoField(tag: tag, value: .varint(v))
        case 1:
            guard pos + 8 <= bytes.count else { return nil }
            var v: UInt64 = 0
            for i in 0..<8 {
                v |= UInt64(bytes[pos + i]) << UInt64(i * 8)
            }
            pos += 8
            return ProtoField(tag: tag, value: .fixed64(v))
        case 2:
            guard let lenU64 = readRawVarint() else { return nil }
            let len = Int(truncatingIfNeeded: lenU64)
            guard len >= 0, pos + len <= bytes.count else { return nil }
            let slice = Data(bytes[pos..<(pos + len)])
            pos += len
            return ProtoField(tag: tag, value: .bytes(slice))
        case 5:
            guard pos + 4 <= bytes.count else { return nil }
            var v: UInt32 = 0
            for i in 0..<4 {
                v |= UInt32(bytes[pos + i]) << UInt32(i * 8)
            }
            pos += 4
            return ProtoField(tag: tag, value: .fixed32(v))
        default:
            return nil
        }
    }
}

private struct ProtoWriter {
    private(set) var data = Data()

    mutating func writeRawVarint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func writeVarint(tag: Int, _ value: UInt64) {
        writeRawVarint(UInt64(tag << 3) | 0)
        writeRawVarint(value)
    }

    mutating func writeBytes(tag: Int, _ payload: Data) {
        writeRawVarint(UInt64(tag << 3) | 2)
        writeRawVarint(UInt64(payload.count))
        data.append(payload)
    }

    mutating func writeString(tag: Int, _ string: String) {
        writeBytes(tag: tag, Data(string.utf8))
    }

    mutating func writeFloat(tag: Int, _ value: Float) {
        writeRawVarint(UInt64(tag << 3) | 5)
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }
}
