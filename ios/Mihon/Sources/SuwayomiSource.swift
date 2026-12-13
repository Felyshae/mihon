import Foundation

struct SuwayomiRemoteSourceDTO: Decodable {
    let id: String
    let name: String
    let lang: String
    let iconUrl: String?
    let supportsLatest: Bool?
}

final class SuwayomiClient {
    static func fetchAvailableSources(
        baseUrl: String,
        username: String,
        password: String
    ) async throws -> [SuwayomiSource] {
        let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty, let url = URL(string: "\(trimmed)/api/v1/source/list") else {
            return []
        }

        var req = URLRequest(url: url, timeoutInterval: 15)
        applyAuth(&req, username: username, password: password)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SourceError.networkFailure(http.statusCode)
        }
        let dtos = try JSONDecoder().decode([SuwayomiRemoteSourceDTO].self, from: data)
        return dtos.map { dto in
            SuwayomiSource(
                baseUrl: trimmed,
                username: username,
                password: password,
                remoteSource: dto
            )
        }
    }

    static func applyAuth(_ request: inout URLRequest, username: String, password: String) {
        guard !username.isEmpty else { return }
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
    }
}

final class SuwayomiSource: MangaSource {
    let descriptor: SourceDescriptor
    private let baseUrl: String
    private let username: String
    private let password: String
    private let rawSourceId: String

    init(
        baseUrl: String,
        username: String,
        password: String,
        remoteSource: SuwayomiRemoteSourceDTO
    ) {
        self.baseUrl = baseUrl
        self.username = username
        self.password = password
        self.rawSourceId = remoteSource.id
        let iconFull = remoteSource.iconUrl.map { path in
            path.hasPrefix("http") ? path : "\(baseUrl)\(path)"
        }
        self.descriptor = SourceDescriptor(
            id: "suwayomi:\(remoteSource.id)",
            numericId: Int64(remoteSource.id) ?? 0,
            name: "\(remoteSource.name) (Suwayomi)",
            language: remoteSource.lang.uppercased(),
            iconUrl: iconFull,
            isLocal: false,
            isSuwayomi: true,
            supportsLatest: remoteSource.supportsLatest ?? true
        )
    }

    func imageHeaders() -> [String: String] {
        guard !username.isEmpty else { return [:] }
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        return ["Authorization": "Basic \(token)"]
    }

    func fetchPopular(page: Int) async throws -> MangaPageResult {
        guard let url = URL(string: "\(baseUrl)/api/v1/source/\(rawSourceId)/popular/\(max(1, page))") else {
            throw SourceError.invalidURL
        }
        return try await fetchMangaList(url: url)
    }

    func fetchLatest(page: Int) async throws -> MangaPageResult {
        guard let url = URL(string: "\(baseUrl)/api/v1/source/\(rawSourceId)/latest/\(max(1, page))") else {
            throw SourceError.invalidURL
        }
        return try await fetchMangaList(url: url)
    }

    func search(query: String, page: Int) async throws -> MangaPageResult {
        guard var comps = URLComponents(string: "\(baseUrl)/api/v1/source/\(rawSourceId)/search") else {
            throw SourceError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "searchTerm", value: query),
            URLQueryItem(name: "pageNum", value: "\(max(1, page))")
        ]
        guard let url = comps.url else { throw SourceError.invalidURL }
        return try await fetchMangaList(url: url)
    }

    func fetchMangaDetails(_ manga: Manga) async throws -> Manga {
        let suwayomiId = extractSuwayomiMangaId(from: manga)
        guard let url = URL(string: "\(baseUrl)/api/v1/manga/\(suwayomiId)/?onlineFetch=true") else {
            throw SourceError.invalidURL
        }
        let data = try await getData(url: url)
        let dto = try JSONDecoder().decode(SuwayomiMangaDTO.self, from: data)
        var updated = mapManga(dto)
        updated.inLibrary = manga.inLibrary
        updated.dateAdded = manga.dateAdded
        updated.categoryIds = manga.categoryIds
        updated.preferredReaderMode = manga.preferredReaderMode
        updated.notes = manga.notes
        return updated
    }

    func fetchChapters(for manga: Manga) async throws -> [Chapter] {
        let suwayomiId = extractSuwayomiMangaId(from: manga)
        guard let url = URL(string: "\(baseUrl)/api/v1/manga/\(suwayomiId)/chapters?onlineFetch=true") else {
            throw SourceError.invalidURL
        }
        let data = try await getData(url: url)
        let dtos = try JSONDecoder().decode([SuwayomiChapterDTO].self, from: data)
        return dtos.enumerated().map { idx, ch in
            let chIdx = ch.index ?? idx
            return Chapter(
                id: "\(manga.id):ch:\(chIdx)",
                mangaId: manga.id,
                remoteUrl: "\(chIdx)",
                name: ch.name ?? "Chapter \(chIdx)",
                chapterNumber: ch.chapterNumber ?? -1,
                scanlator: ch.scanlator,
                dateUpload: ch.uploadDate.map { Date(timeIntervalSince1970: Double($0) / 1000.0) },
                read: ch.read ?? false,
                bookmark: ch.bookmarked ?? false,
                lastPageRead: ch.lastPageRead ?? 0,
                totalPages: ch.pageCount ?? 0,
                sourceOrder: idx
            )
        }
    }

    func fetchPages(for chapter: Chapter, manga: Manga) async throws -> [ReaderPage] {
        let suwayomiId = extractSuwayomiMangaId(from: manga)
        let chapterIdx = chapter.remoteUrl
        var pageCount = chapter.totalPages

        if pageCount <= 0,
           let chUrl = URL(string: "\(baseUrl)/api/v1/manga/\(suwayomiId)/chapter/\(chapterIdx)") {
            let data = try await getData(url: chUrl)
            let dto = try JSONDecoder().decode(SuwayomiChapterDTO.self, from: data)
            pageCount = dto.pageCount ?? 0
        }

        guard pageCount > 0 else { return [] }
        let headers = imageHeaders()
        return (0..<pageCount).map { idx in
            ReaderPage(
                index: idx,
                imageUrl: "\(baseUrl)/api/v1/manga/\(suwayomiId)/chapter/\(chapterIdx)/page/\(idx)",
                headers: headers
            )
        }
    }

    private func fetchMangaList(url: URL) async throws -> MangaPageResult {
        let data = try await getData(url: url)
        let page = try JSONDecoder().decode(SuwayomiMangaPageDTO.self, from: data)
        return MangaPageResult(
            mangas: page.mangaList.map(mapManga),
            hasNextPage: page.hasNextPage ?? false
        )
    }

    private func getData(url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 30)
        SuwayomiClient.applyAuth(&req, username: username, password: password)
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SourceError.networkFailure(http.statusCode)
        }
        return data
    }

    private func extractSuwayomiMangaId(from manga: Manga) -> String {
        if let last = manga.id.split(separator: ":").last {
            return String(last)
        }
        return manga.remoteUrl
    }

    private func mapManga(_ dto: SuwayomiMangaDTO) -> Manga {
        let thumb = dto.thumbnailUrl.map { path in
            path.hasPrefix("http") ? path : "\(baseUrl)\(path)"
        }
        let status: MangaStatus = {
            switch (dto.status ?? "").uppercased() {
            case "ONGOING": return .ongoing
            case "COMPLETED": return .completed
            case "LICENSED": return .licensed
            case "PUBLISHING_FINISHED": return .publishingFinished
            case "CANCELLED": return .cancelled
            case "ON_HIATUS": return .onHiatus
            default: return .unknown
            }
        }()
        return Manga(
            id: "\(descriptor.id):\(dto.id)",
            sourceId: descriptor.id,
            remoteUrl: dto.url ?? "\(dto.id)",
            title: dto.title ?? "Untitled",
            author: dto.author,
            artist: dto.artist,
            synopsis: dto.description,
            genres: dto.genre ?? [],
            status: status,
            thumbnailUrl: thumb,
            numericSourceId: descriptor.numericId
        )
    }
}

private struct SuwayomiMangaPageDTO: Decodable {
    let mangaList: [SuwayomiMangaDTO]
    let hasNextPage: Bool?
}

private struct SuwayomiMangaDTO: Decodable {
    let id: Int
    let url: String?
    let title: String?
    let artist: String?
    let author: String?
    let description: String?
    let genre: [String]?
    let status: String?
    let thumbnailUrl: String?
}

private struct SuwayomiChapterDTO: Decodable {
    let index: Int?
    let name: String?
    let uploadDate: Int64?
    let chapterNumber: Double?
    let scanlator: String?
    let read: Bool?
    let bookmarked: Bool?
    let lastPageRead: Int?
    let pageCount: Int?
}
