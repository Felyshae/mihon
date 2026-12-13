import Foundation

protocol MangaSource {
    var descriptor: SourceDescriptor { get }
    func imageHeaders() -> [String: String]
    func fetchPopular(page: Int) async throws -> MangaPageResult
    func fetchLatest(page: Int) async throws -> MangaPageResult
    func search(query: String, page: Int) async throws -> MangaPageResult
    func fetchMangaDetails(_ manga: Manga) async throws -> Manga
    func fetchChapters(for manga: Manga) async throws -> [Chapter]
    func fetchPages(for chapter: Chapter, manga: Manga) async throws -> [ReaderPage]
}

enum SourceError: LocalizedError {
    case invalidURL
    case networkFailure(Int)
    case emptyResponse
    case unsupportedOperation(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid source URL."
        case .networkFailure(let code):
            return "Server returned HTTP \(code)."
        case .emptyResponse:
            return "No data returned from source."
        case .unsupportedOperation(let msg):
            return msg
        }
    }
}
