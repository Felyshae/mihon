import Foundation

final class LocalMangaSource: MangaSource {
    let descriptor = SourceDescriptor(
        id: "local",
        numericId: 0,
        name: "Local Source (CBZ / ZIP)",
        language: "LOCAL",
        iconUrl: nil,
        isLocal: true,
        isSuwayomi: false,
        supportsLatest: true
    )

    private let localDirectory: URL
    private let coversDirectory: URL

    init(documentsDirectory: URL) {
        self.localDirectory = documentsDirectory.appendingPathComponent("Local", isDirectory: true)
        self.coversDirectory = documentsDirectory.appendingPathComponent("LocalCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: localDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
    }

    var rootFolderURL: URL { localDirectory }

    func imageHeaders() -> [String: String] { [:] }

    func fetchPopular(page: Int) async throws -> MangaPageResult {
        MangaPageResult(mangas: scanLocalMangas(), hasNextPage: false)
    }

    func fetchLatest(page: Int) async throws -> MangaPageResult {
        MangaPageResult(mangas: scanLocalMangas(), hasNextPage: false)
    }

    func search(query: String, page: Int) async throws -> MangaPageResult {
        let all = scanLocalMangas()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return MangaPageResult(mangas: all, hasNextPage: false) }
        return MangaPageResult(
            mangas: all.filter { $0.title.lowercased().contains(q) },
            hasNextPage: false
        )
    }

    func fetchMangaDetails(_ manga: Manga) async throws -> Manga {
        manga
    }

    func fetchChapters(for manga: Manga) async throws -> [Chapter] {
        let itemURL = localDirectory.appendingPathComponent(manga.remoteUrl)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: itemURL.path, isDirectory: &isDir) else {
            return []
        }

        if isDir.boolValue {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: itemURL,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            let archives = contents.filter { isArchive($0) }.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending
            }
            return archives.enumerated().map { idx, file in
                let entries = ZipArchiveReader.listImageEntries(at: file)
                let title = file.deletingPathExtension().lastPathComponent
                let modDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                return Chapter(
                    id: "\(manga.id):ch:\(file.lastPathComponent)",
                    mangaId: manga.id,
                    remoteUrl: file.lastPathComponent,
                    name: title,
                    chapterNumber: Double(archives.count - idx),
                    dateUpload: modDate,
                    totalPages: entries.count,
                    sourceOrder: idx,
                    localArchivePath: file.path
                )
            }
        } else if isArchive(itemURL) {
            let entries = ZipArchiveReader.listImageEntries(at: itemURL)
            let modDate = (try? itemURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            return [
                Chapter(
                    id: "\(manga.id):ch:1",
                    mangaId: manga.id,
                    remoteUrl: itemURL.lastPathComponent,
                    name: itemURL.deletingPathExtension().lastPathComponent,
                    chapterNumber: 1,
                    dateUpload: modDate,
                    totalPages: entries.count,
                    sourceOrder: 0,
                    localArchivePath: itemURL.path
                )
            ]
        }
        return []
    }

    func fetchPages(for chapter: Chapter, manga: Manga) async throws -> [ReaderPage] {
        let archivePath: String = {
            if let existing = chapter.localArchivePath, FileManager.default.fileExists(atPath: existing) {
                return existing
            }
            let base = localDirectory.appendingPathComponent(manga.remoteUrl)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: base.path, isDirectory: &isDir), isDir.boolValue {
                return base.appendingPathComponent(chapter.remoteUrl).path
            }
            return base.path
        }()

        let fileURL = URL(fileURLWithPath: archivePath)
        let entries = ZipArchiveReader.listImageEntries(at: fileURL)
        return entries.enumerated().map { idx, entry in
            ReaderPage(
                index: idx,
                imageUrl: nil,
                localFileUrl: nil,
                archivePath: archivePath,
                archiveEntryName: entry.name,
                headers: [:]
            )
        }
    }

    func scanLocalMangas() -> [Manga] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: localDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var mangas: [Manga] = []
        for url in items.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                let sub = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                let archives = sub.filter { isArchive($0) }.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }
                guard let firstArchive = archives.first else { continue }
                let coverURL = ensureCover(forKey: url.lastPathComponent, archiveURL: firstArchive)
                mangas.append(
                    Manga(
                        id: "local:\(url.lastPathComponent)",
                        sourceId: "local",
                        remoteUrl: url.lastPathComponent,
                        title: url.lastPathComponent,
                        author: "Local Files",
                        synopsis: "Local manga folder (\(archives.count) CBZ/ZIP archive(s)) in On My iPhone > Mihon > Local.",
                        genres: ["Local"],
                        status: .ongoing,
                        thumbnailUrl: coverURL?.absoluteString
                    )
                )
            } else if isArchive(url) {
                let title = url.deletingPathExtension().lastPathComponent
                let coverURL = ensureCover(forKey: url.lastPathComponent, archiveURL: url)
                mangas.append(
                    Manga(
                        id: "local:\(url.lastPathComponent)",
                        sourceId: "local",
                        remoteUrl: url.lastPathComponent,
                        title: title,
                        author: "Local Archive",
                        synopsis: "Imported CBZ/ZIP comic archive stored locally on device.",
                        genres: ["Local", "CBZ"],
                        status: .completed,
                        thumbnailUrl: coverURL?.absoluteString
                    )
                )
            }
        }
        return mangas
    }

    private func ensureCover(forKey key: String, archiveURL: URL) -> URL? {
        let safeName = key.replacingOccurrences(of: "/", with: "_") + ".jpg"
        let dest = coversDirectory.appendingPathComponent(safeName)
        if FileManager.default.fileExists(atPath: dest.path) {
            return dest
        }
        if let imgData = ZipArchiveReader.extractFirstImageData(at: archiveURL) {
            try? imgData.write(to: dest, options: .atomic)
            return dest
        }
        return nil
    }

    private func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "cbz" || ext == "zip"
    }
}
