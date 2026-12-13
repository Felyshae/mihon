import Foundation

final class MangaDexSource: MangaSource {
    let descriptor: SourceDescriptor
    private let languagesProvider: () -> [String]
    private let dataSaverProvider: () -> Bool
    private let showNsfwProvider: () -> Bool

    init(
        languagesProvider: @escaping () -> [String],
        dataSaverProvider: @escaping () -> Bool,
        showNsfwProvider: @escaping () -> Bool
    ) {
        self.languagesProvider = languagesProvider
        self.dataSaverProvider = dataSaverProvider
        self.showNsfwProvider = showNsfwProvider
        self.descriptor = SourceDescriptor(
            id: "mangadex",
            numericId: TachibkCodec.mangaDexNumericId,
            name: "MangaDex",
            language: "Multi (EN / ID / JA)",
            iconUrl: "https://mangadex.org/favicon.ico",
            isLocal: false,
            isSuwayomi: false,
            supportsLatest: true
        )
    }

    func imageHeaders() -> [String: String] {
        ["Referer": "https://mangadex.org/"]
    }

    func fetchPopular(page: Int) async throws -> MangaPageResult {
        try await queryMangaList(
            page: page,
            extraItems: [URLQueryItem(name: "order[followedCount]", value: "desc")]
        )
    }

    func fetchLatest(page: Int) async throws -> MangaPageResult {
        try await queryMangaList(
            page: page,
            extraItems: [URLQueryItem(name: "order[latestUploadedChapter]", value: "desc")]
        )
    }

    func search(query: String, page: Int) async throws -> MangaPageResult {
        var extra: [URLQueryItem] = []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            extra.append(URLQueryItem(name: "title", value: trimmed))
            extra.append(URLQueryItem(name: "order[relevance]", value: "desc"))
        } else {
            extra.append(URLQueryItem(name: "order[followedCount]", value: "desc"))
        }
        return try await queryMangaList(page: page, extraItems: extra)
    }

    func fetchMangaDetails(_ manga: Manga) async throws -> Manga {
        let uuid = extractUUID(from: manga)
        guard var comps = URLComponents(string: "https://api.mangadex.org/manga/\(uuid)") else {
            throw SourceError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "includes[]", value: "artist")
        ]
        guard let url = comps.url else { throw SourceError.invalidURL }
        let data = try await getData(url: url)
        let single = try JSONDecoder().decode(MDSingleResponse.self, from: data)
        var parsed = mapManga(single.data)
        parsed.inLibrary = manga.inLibrary
        parsed.dateAdded = manga.dateAdded
        parsed.categoryIds = manga.categoryIds
        parsed.preferredReaderMode = manga.preferredReaderMode
        parsed.notes = manga.notes
        return parsed
    }

    func fetchChapters(for manga: Manga) async throws -> [Chapter] {
        let uuid = extractUUID(from: manga)
        let langs = languagesProvider()
        let activeLangs = langs.isEmpty ? ["en", "id"] : langs

        var allItems: [MDChapterData] = []
        var offset = 0
        let limit = 100

        while offset < 500 {
            guard var comps = URLComponents(string: "https://api.mangadex.org/manga/\(uuid)/feed") else {
                throw SourceError.invalidURL
            }
            var items: [URLQueryItem] = [
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "order[chapter]", value: "desc"),
                URLQueryItem(name: "includes[]", value: "scanlation_group"),
                URLQueryItem(name: "includeEmptyPages", value: "0")
            ]
            for lang in activeLangs {
                items.append(URLQueryItem(name: "translatedLanguage[]", value: lang))
            }
            for rating in allowedRatings() {
                items.append(URLQueryItem(name: "contentRating[]", value: rating))
            }
            comps.queryItems = items

            guard let url = comps.url else { break }
            let data = try await getData(url: url)
            let feed = try JSONDecoder().decode(MDChapterFeedResponse.self, from: data)
            allItems.append(contentsOf: feed.data)

            offset += limit
            if allItems.count >= feed.total || feed.data.isEmpty {
                break
            }
        }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallbackFormatter = ISO8601DateFormatter()

        return allItems.enumerated().compactMap { index, ch -> Chapter? in
            if ch.attributes.externalUrl != nil && (ch.attributes.pages ?? 0) == 0 {
                return nil
            }
            let chNumStr = ch.attributes.chapter ?? ""
            let chNum = Double(chNumStr) ?? -1
            let vol = ch.attributes.volume
            let rawTitle = (ch.attributes.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            var displayParts: [String] = []
            if let v = vol, !v.isEmpty {
                displayParts.append("Vol.\(v)")
            }
            if !chNumStr.isEmpty {
                displayParts.append("Ch.\(chNumStr)")
            } else {
                displayParts.append("Oneshot")
            }
            if !rawTitle.isEmpty {
                displayParts.append("- \(rawTitle)")
            }
            let displayName = displayParts.joined(separator: " ")

            let scanlators = ch.relationships
                .filter { $0.type == "scanlation_group" }
                .compactMap { $0.attributes?.name }
            let langTag = ch.attributes.translatedLanguage?.uppercased()
            let scanDisplay: String? = {
                let group = scanlators.joined(separator: ", ")
                if let l = langTag, !group.isEmpty { return "[\(l)] \(group)" }
                if let l = langTag { return "[\(l)]" }
                return group.isEmpty ? nil : group
            }()

            let dateStr = ch.attributes.publishAt ?? ch.attributes.readableAt ?? ch.attributes.createdAt
            let pubDate = dateStr.flatMap { isoFormatter.date(from: $0) ?? fallbackFormatter.date(from: $0) }

            return Chapter(
                id: "mangadex:ch:\(ch.id)",
                mangaId: manga.id,
                remoteUrl: "/chapter/\(ch.id)",
                name: displayName,
                chapterNumber: chNum,
                volume: vol,
                scanlator: scanDisplay,
                language: ch.attributes.translatedLanguage,
                dateUpload: pubDate,
                dateFetch: Date(),
                totalPages: ch.attributes.pages ?? 0,
                sourceOrder: index
            )
        }
    }

    func fetchPages(for chapter: Chapter, manga: Manga) async throws -> [ReaderPage] {
        let chUUID = chapter.remoteUrl
            .replacingOccurrences(of: "/chapter/", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "https://api.mangadex.org/at-home/server/\(chUUID)") else {
            throw SourceError.invalidURL
        }
        let data = try await getData(url: url)
        let server = try JSONDecoder().decode(MDAtHomeResponse.self, from: data)
        let useSaver = dataSaverProvider() && !server.chapter.dataSaver.isEmpty
        let folder = useSaver ? "data-saver" : "data"
        let files = useSaver ? server.chapter.dataSaver : server.chapter.data

        return files.enumerated().map { idx, fileName in
            ReaderPage(
                index: idx,
                imageUrl: "\(server.baseUrl)/\(folder)/\(server.chapter.hash)/\(fileName)",
                headers: imageHeaders()
            )
        }
    }

    // MARK: - Helpers

    private func allowedRatings() -> [String] {
        if showNsfwProvider() {
            return ["safe", "suggestive", "erotica", "pornographic"]
        }
        return ["safe", "suggestive"]
    }

    private func queryMangaList(page: Int, extraItems: [URLQueryItem]) async throws -> MangaPageResult {
        let limit = 24
        let offset = max(0, (page - 1) * limit)
        guard var comps = URLComponents(string: "https://api.mangadex.org/manga") else {
            throw SourceError.invalidURL
        }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "offset", value: "\(offset)"),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "includes[]", value: "artist"),
            URLQueryItem(name: "hasAvailableChapters", value: "true")
        ]
        for rating in allowedRatings() {
            items.append(URLQueryItem(name: "contentRating[]", value: rating))
        }
        items.append(contentsOf: extraItems)
        comps.queryItems = items

        guard let url = comps.url else { throw SourceError.invalidURL }
        let data = try await getData(url: url)
        let list = try JSONDecoder().decode(MDListResponse.self, from: data)
        let mangas = list.data.map(mapManga)
        let hasNext = (offset + mangas.count) < list.total
        return MangaPageResult(mangas: mangas, hasNextPage: hasNext)
    }

    private func getData(url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.setValue("Mihon-iOS/0.19.0", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SourceError.networkFailure(http.statusCode)
        }
        return data
    }

    private func extractUUID(from manga: Manga) -> String {
        let cleaned = manga.remoteUrl
            .replacingOccurrences(of: "https://mangadex.org", with: "")
            .replacingOccurrences(of: "/manga/", with: "")
            .replacingOccurrences(of: "/title/", with: "")
            .split(separator: "/")
            .first
            .map(String.init) ?? ""
        if !cleaned.isEmpty { return cleaned }
        return manga.id.replacingOccurrences(of: "mangadex:", with: "")
    }

    private func mapManga(_ item: MDMangaData) -> Manga {
        let titleDict = item.attributes.title ?? [:]
        let title = titleDict["en"]
            ?? titleDict["ja-ro"]
            ?? titleDict["id"]
            ?? titleDict["ja"]
            ?? titleDict.values.first
            ?? "Untitled"

        let descDict = item.attributes.description ?? [:]
        let desc = descDict["id"] ?? descDict["en"] ?? descDict.values.first

        let authors = item.relationships
            .filter { $0.type == "author" }
            .compactMap { $0.attributes?.name }
        let artists = item.relationships
            .filter { $0.type == "artist" }
            .compactMap { $0.attributes?.name }
        let coverFile = item.relationships
            .first(where: { $0.type == "cover_art" && $0.attributes?.fileName != nil })?
            .attributes?.fileName

        let coverUrl = coverFile.map {
            "https://uploads.mangadex.org/covers/\(item.id)/\($0).512.jpg"
        }

        let genres: [String] = (item.attributes.tags ?? []).compactMap { tag in
            tag.attributes.name?["en"] ?? tag.attributes.name?.values.first
        }

        let status: MangaStatus = {
            switch (item.attributes.status ?? "").lowercased() {
            case "ongoing": return .ongoing
            case "completed": return .completed
            case "hiatus": return .onHiatus
            case "cancelled": return .cancelled
            default: return .unknown
            }
        }()

        return Manga(
            id: "mangadex:\(item.id)",
            sourceId: "mangadex",
            remoteUrl: "/manga/\(item.id)",
            title: title,
            author: authors.isEmpty ? nil : authors.joined(separator: ", "),
            artist: artists.isEmpty ? nil : artists.joined(separator: ", "),
            synopsis: desc,
            genres: genres,
            status: status,
            thumbnailUrl: coverUrl,
            numericSourceId: TachibkCodec.mangaDexNumericId
        )
    }
}

// MARK: - MangaDex DTOs

private struct MDListResponse: Decodable {
    let data: [MDMangaData]
    let total: Int
}

private struct MDSingleResponse: Decodable {
    let data: MDMangaData
}

private struct MDMangaData: Decodable {
    let id: String
    let attributes: MDMangaAttributes
    let relationships: [MDRelationship]
}

private struct MDMangaAttributes: Decodable {
    let title: [String: String]?
    let description: [String: String]?
    let status: String?
    let tags: [MDTag]?
}

private struct MDTag: Decodable {
    let attributes: MDTagAttributes
}

private struct MDTagAttributes: Decodable {
    let name: [String: String]?
}

private struct MDRelationship: Decodable {
    let id: String
    let type: String
    let attributes: MDRelationshipAttributes?
}

private struct MDRelationshipAttributes: Decodable {
    let name: String?
    let fileName: String?
}

private struct MDChapterFeedResponse: Decodable {
    let data: [MDChapterData]
    let total: Int
}

private struct MDChapterData: Decodable {
    let id: String
    let attributes: MDChapterAttributes
    let relationships: [MDRelationship]
}

private struct MDChapterAttributes: Decodable {
    let title: String?
    let volume: String?
    let chapter: String?
    let pages: Int?
    let translatedLanguage: String?
    let publishAt: String?
    let readableAt: String?
    let createdAt: String?
    let externalUrl: String?
}

private struct MDAtHomeResponse: Decodable {
    let baseUrl: String
    let chapter: MDAtHomeChapter
}

private struct MDAtHomeChapter: Decodable {
    let hash: String
    let data: [String]
    let dataSaver: [String]
}
