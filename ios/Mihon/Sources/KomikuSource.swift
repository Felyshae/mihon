import Foundation

final class KomikuSource: MangaSource {
    let descriptor = SourceDescriptor(
        id: "komiku",
        numericId: 718293045192837465,
        name: "Komiku",
        language: "ID (Bahasa Indonesia)",
        iconUrl: "https://komiku.org/favicon.ico",
        isLocal: false,
        isSuwayomi: false,
        supportsLatest: true
    )

    private let baseURL = "https://komiku.org"
    private let apiBase = "https://api.komiku.org"
    private let trendingAPI = "https://analytics.komiku.org/api/popular/active/"
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1"

    func imageHeaders() -> [String: String] {
        [
            "Referer": "https://komiku.org/",
            "User-Agent": userAgent
        ]
    }

    func fetchPopular(page: Int) async throws -> MangaPageResult {
        if page == 1, let trending = try? await fetchTrending(), !trending.isEmpty {
            return MangaPageResult(mangas: trending, hasNextPage: true)
        }
        let mangas = try await fetchBgePage(page: page)
        return MangaPageResult(mangas: mangas, hasNextPage: !mangas.isEmpty)
    }

    func fetchLatest(page: Int) async throws -> MangaPageResult {
        let mangas = try await fetchBgePage(page: page)
        return MangaPageResult(mangas: mangas, hasNextPage: !mangas.isEmpty)
    }

    func search(query: String, page: Int) async throws -> MangaPageResult {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty,
              let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return try await fetchLatest(page: page)
        }
        let (html, _) = try await fetchHTML("\(apiBase)/?post_type=manga&s=\(encoded)")
        return MangaPageResult(mangas: parseBgeCards(html), hasNextPage: false)
    }

    func fetchMangaDetails(_ manga: Manga) async throws -> Manga {
        let targetURL = manga.remoteUrl.hasPrefix("http") ? manga.remoteUrl : "\(baseURL)\(manga.remoteUrl)"
        let (html, finalURL) = try await fetchHTML(targetURL)
        let finalStr = finalURL.absoluteString

        var title = cleanText(firstMatch(in: html, pattern: #"<h1[^>]*>(.*?)</h1>"#) ?? manga.title)
        title = title.replacingOccurrences(of: #"(?i)^Komik\s+"#, with: "", options: .regularExpression)

        let coverRaw = firstMatch(in: html, pattern: #"<div\s+class="ims"[^>]*>.*?<img[^>]+(?:data-src|src)="([^"]+)""#) ?? ""
        let cover = resolveURL(decodeEntities(coverRaw), base: finalStr)
        let synopsis = cleanText(firstMatch(in: html, pattern: #"<p\s+class="desc"[^>]*>(.*?)</p>"#) ?? "")

        var author: String? = manga.author
        var status: MangaStatus = manga.status
        if let tableBlock = firstMatch(in: html, pattern: #"<table\s+class="inftable"[^>]*>(.*?)</table>"#) {
            for row in allFullMatches(in: tableBlock, pattern: #"<tr[^>]*>\s*<td[^>]*>.*?</td>\s*<td[^>]*>.*?</td>\s*</tr>"#) {
                if let pair = firstTwoGroups(in: row, pattern: #"<td[^>]*>(.*?)</td>\s*<td[^>]*>(.*?)</td>"#) {
                    let k = cleanText(pair.0).lowercased()
                    let v = cleanText(pair.1)
                    if k.contains("pengarang") || k.contains("author") {
                        author = v
                    } else if k.contains("status") {
                        let low = v.lowercased()
                        if low.contains("ongoing") || low.contains("berjalan") {
                            status = .ongoing
                        } else if low.contains("end") || low.contains("tamat") || low.contains("completed") {
                            status = .completed
                        }
                    }
                }
            }
        }

        var genres: [String] = []
        if let genreBlock = firstMatch(in: html, pattern: #"<ul\s+class="genre"[^>]*>(.*?)</ul>"#) {
            for li in allMatches(in: genreBlock, pattern: #"<li[^>]*>(.*?)</li>"#) {
                let g = cleanText(li)
                if !g.isEmpty && !genres.contains(g) { genres.append(g) }
            }
        }

        var copy = manga
        copy.remoteUrl = finalStr
        if !title.isEmpty { copy.title = title }
        if !cover.isEmpty { copy.thumbnailUrl = cover }
        if !synopsis.isEmpty { copy.synopsis = synopsis }
        if let author = author, !author.isEmpty { copy.author = author }
        if !genres.isEmpty { copy.genres = genres }
        copy.status = status
        return copy
    }

    func fetchChapters(for manga: Manga) async throws -> [Chapter] {
        let targetURL = manga.remoteUrl.hasPrefix("http") ? manga.remoteUrl : "\(baseURL)\(manga.remoteUrl)"
        let (html, finalURL) = try await fetchHTML(targetURL)
        let finalStr = finalURL.absoluteString

        var chapters: [Chapter] = []
        var seen = Set<String>()
        let rows = allMatches(in: html, pattern: #"<td\s+class="judulseries"[^>]*>(.*?)</tr>"#)
        for (idx, row) in rows.enumerated() {
            guard let pair = firstTwoGroups(in: row, pattern: #"<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>"#) else { continue }
            let chURL = resolveURL(decodeEntities(pair.0), base: finalStr)
            if seen.contains(chURL) { continue }
            seen.insert(chURL)
            let name = cleanText(pair.1)
            let dateStr = cleanText(firstMatch(in: row, pattern: #"<td\s+class="tanggalseries"[^>]*>(.*?)</td>"#) ?? "")

            chapters.append(
                Chapter(
                    id: "\(manga.id):ch:\(chURL)",
                    mangaId: manga.id,
                    remoteUrl: chURL,
                    name: name.isEmpty ? "Chapter \(rows.count - idx)" : name,
                    chapterNumber: Double(rows.count - idx),
                    scanlator: dateStr.isEmpty ? "Komiku ID" : dateStr,
                    language: "id",
                    sourceOrder: idx
                )
            )
        }
        return chapters
    }

    func fetchPages(for chapter: Chapter, manga: Manga) async throws -> [ReaderPage] {
        let targetURL = chapter.remoteUrl.hasPrefix("http") ? chapter.remoteUrl : "\(baseURL)\(chapter.remoteUrl)"
        let (html, finalURL) = try await fetchHTML(targetURL)
        let finalStr = finalURL.absoluteString

        var images: [String] = []
        var seen = Set<String>()
        let imgTags = allFullMatches(in: html, pattern: #"<img[^>]+class="[^"]*\bww\b[^"]*"[^>]*>"#)
        for tag in imgTags {
            let srcRaw = firstMatch(in: tag, pattern: #"data-src="([^"]+)""#)
                ?? firstMatch(in: tag, pattern: #"src="([^"]+)""#)
                ?? ""
            let cleaned = decodeEntities(srcRaw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !cleaned.hasPrefix("data:") else { continue }
            let full = resolveURL(cleaned, base: finalStr)
            if !seen.contains(full) {
                seen.insert(full)
                images.append(full)
            }
        }

        let headers = imageHeaders()
        return images.enumerated().map { idx, url in
            ReaderPage(index: idx, imageUrl: url, headers: headers)
        }
    }

    // MARK: - Helpers

    private func fetchTrending() async throws -> [Manga] {
        struct APIResponse: Decodable {
            struct Item: Decodable {
                struct Fields: Decodable { let thumbnail: String? }
                let idSeries: Int?
                let title: String?
                let genres: [String]?
                let publicationStatus: String?
                let thumbnail: String?
                let fields: Fields?
            }
            let items: [Item]?
        }

        let (data, _) = try await fetchData(from: "\(trendingAPI)?format=json&limit=24")
        let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
        return (decoded.items ?? []).compactMap { it in
            guard let idSeries = it.idSeries, let title = it.title else { return nil }
            let thumb = it.thumbnail ?? it.fields?.thumbnail
            let remote = "\(baseURL)/p/redirect?idSeries=\(idSeries)"
            return Manga(
                id: "komiku:\(idSeries)",
                sourceId: "komiku",
                remoteUrl: remote,
                title: title,
                genres: (it.genres ?? []).map { $0.capitalized },
                status: (it.publicationStatus ?? "").lowercased().contains("end") ? .completed : .ongoing,
                thumbnailUrl: thumb,
                numericSourceId: descriptor.numericId
            )
        }
    }

    private func fetchBgePage(page: Int) async throws -> [Manga] {
        let url = page <= 1 ? "\(apiBase)/manga/" : "\(apiBase)/manga/page/\(page)/"
        let (html, _) = try await fetchHTML(url)
        return parseBgeCards(html)
    }

    private func parseBgeCards(_ html: String) -> [Manga] {
        let parts = html.components(separatedBy: #"<div class="bge">"#)
        guard parts.count > 1 else { return [] }
        var items: [Manga] = []
        for block in parts.dropFirst() {
            let linkRaw = firstMatch(in: block, pattern: #"<a[^>]+href="([^"]+/manga/[^"]+)""#)
                ?? firstMatch(in: block, pattern: #"<div\s+class="bgei"[^>]*>.*?<a[^>]+href="([^"]+)""#)
                ?? ""
            let mangaURL = resolveURL(decodeEntities(linkRaw), base: baseURL)
            let imgRaw = firstMatch(in: block, pattern: #"<img[^>]+(?:data-src|src)="([^"]+)""#) ?? ""
            let thumb = resolveURL(decodeEntities(imgRaw), base: baseURL)
            let title = cleanText(firstMatch(in: block, pattern: #"<h3[^>]*>(.*?)</h3>"#) ?? "")
            let desc = cleanText(firstMatch(in: block, pattern: #"<p[^>]*>(.*?)</p>"#) ?? "")

            if !title.isEmpty && !mangaURL.isEmpty {
                let slug = mangaURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    .components(separatedBy: "/").last ?? mangaURL
                items.append(
                    Manga(
                        id: "komiku:\(slug)",
                        sourceId: "komiku",
                        remoteUrl: mangaURL,
                        title: title,
                        synopsis: desc.isEmpty ? nil : desc,
                        thumbnailUrl: thumb.isEmpty ? nil : thumb,
                        numericSourceId: descriptor.numericId
                    )
                )
            }
        }
        return items
    }

    private func fetchData(from urlString: String) async throws -> (Data, URL) {
        guard let url = URL(string: urlString) else { throw SourceError.invalidURL }
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://komiku.org/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SourceError.networkFailure(http.statusCode)
        }
        return (data, response.url ?? url)
    }

    private func fetchHTML(_ urlString: String) async throws -> (String, URL) {
        let (data, finalURL) = try await fetchData(from: urlString)
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (html, finalURL)
    }

    private func resolveURL(_ raw: String, base: String) -> String {
        guard !raw.isEmpty else { return "" }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") { return raw }
        if let b = URL(string: base), let resolved = URL(string: raw, relativeTo: b)?.absoluteURL {
            return resolved.absoluteString
        }
        return raw
    }

    private func cleanText(_ html: String) -> String {
        let noTags = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeEntities(noTags)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#038;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&#8217;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private func firstTwoGroups(in text: String, pattern: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 2,
              let r1 = Range(match.range(at: 1), in: text),
              let r2 = Range(match.range(at: 2), in: text) else { return nil }
        return (String(text[r1]), String(text[r2]))
    }

    private func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { m in
            guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    private func allFullMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { m in
            guard let r = Range(m.range(at: 0), in: text) else { return nil }
            return String(text[r])
        }
    }
}
