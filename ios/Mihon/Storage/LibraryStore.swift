import Foundation
import SwiftUI

struct ChapterUpdateItem: Identifiable {
    let manga: Manga
    let chapter: Chapter
    var id: String { chapter.id }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published var mangas: [Manga] = []
    @Published var chaptersByMangaId: [String: [Chapter]] = [:]
    @Published var categories: [MangaCategory] = []
    @Published var history: [HistoryEntry] = []
    @Published var downloads: [String: DownloadTaskItem] = [:]
    @Published var settings: AppSettings = AppSettings() {
        didSet { saveSettings() }
    }
    @Published var suwayomiSources: [SuwayomiSource] = []
    @Published var isUpdatingLibrary = false
    @Published var statusBannerMessage: String?

    let documentsDirectory: URL
    let downloadsDirectory: URL
    private let persistenceDirectory: URL
    private let persistQueue = DispatchQueue(label: "app.mihon.persist", qos: .utility)
    private var saveGenerations: [String: Int] = [:]
    let localSource: LocalMangaSource
    let komikuSource: KomikuSource
    private(set) lazy var mangaDexSource: MangaDexSource = MangaDexSource(
        languagesProvider: { [weak self] in self?.settings.mangaDexLanguages ?? ["en", "id"] },
        dataSaverProvider: { [weak self] in self?.settings.mangaDexDataSaver ?? false },
        showNsfwProvider: { [weak self] in self?.settings.showNsfwSources ?? false }
    )

    init() {
        let fallbackHome = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fallbackHome.appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        self.documentsDirectory = docs

        let appSupportBase = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? docs
        let appSupport = appSupportBase.appendingPathComponent("MihonStore", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.persistenceDirectory = appSupport

        let dlDir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
        self.downloadsDirectory = dlDir

        self.localSource = LocalMangaSource(documentsDirectory: docs)
        self.komikuSource = KomikuSource()

        loadAll()

        if !settings.suwayomiServerUrl.isEmpty {
            Task { await refreshSuwayomiSources() }
        }
    }

    // MARK: - Sources Registry

    var allSources: [MangaSource] {
        var list: [MangaSource] = [komikuSource, mangaDexSource, localSource]
        list.append(contentsOf: suwayomiSources)
        return list
    }

    func source(for id: String) -> MangaSource? {
        allSources.first(where: { $0.descriptor.id == id })
    }

    func sourceName(for id: String) -> String {
        if let found = source(for: id) {
            return found.descriptor.name
        }
        if id.hasPrefix("backup:") {
            return "Backup Source (\(id.replacingOccurrences(of: "backup:", with: "")))"
        }
        return id
    }

    func refreshSuwayomiSources() async {
        let url = settings.suwayomiServerUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            suwayomiSources = []
            return
        }
        do {
            let fetched = try await SuwayomiClient.fetchAvailableSources(
                baseUrl: url,
                username: settings.suwayomiUsername,
                password: settings.suwayomiPassword
            )
            self.suwayomiSources = fetched
        } catch {
            self.statusBannerMessage = "Suwayomi connection error: \(error.localizedDescription)"
        }
    }

    // MARK: - Library & Manga Operations

    var libraryMangas: [Manga] {
        mangas.filter { $0.inLibrary }
    }

    func manga(withId id: String) -> Manga? {
        mangas.first(where: { $0.id == id })
    }

    func upsertManga(_ incoming: Manga) -> Manga {
        if let idx = mangas.firstIndex(where: { $0.id == incoming.id }) {
            var existing = mangas[idx]
            existing.title = incoming.title
            if let a = incoming.author { existing.author = a }
            if let ar = incoming.artist { existing.artist = ar }
            if let s = incoming.synopsis { existing.synopsis = s }
            if !incoming.genres.isEmpty { existing.genres = incoming.genres }
            if incoming.status != .unknown { existing.status = incoming.status }
            if let t = incoming.thumbnailUrl { existing.thumbnailUrl = t }
            existing.lastUpdated = Date()
            mangas[idx] = existing
            saveMangas()
            return existing
        } else {
            mangas.append(incoming)
            saveMangas()
            return incoming
        }
    }

    func toggleFavorite(_ manga: Manga, categoryIds: [Int64]? = nil) {
        if let idx = mangas.firstIndex(where: { $0.id == manga.id }) {
            mangas[idx].inLibrary.toggle()
            if mangas[idx].inLibrary {
                mangas[idx].dateAdded = Date()
                if let cats = categoryIds {
                    mangas[idx].categoryIds = cats
                }
            }
        } else {
            var copy = manga
            copy.inLibrary = true
            copy.dateAdded = Date()
            copy.categoryIds = categoryIds ?? []
            mangas.append(copy)
        }
        saveMangas()
    }

    func setCategories(for mangaId: String, categoryIds: [Int64]) {
        guard let idx = mangas.firstIndex(where: { $0.id == mangaId }) else { return }
        mangas[idx].categoryIds = categoryIds
        saveMangas()
    }

    func setPreferredReaderMode(for mangaId: String, mode: ReaderMode?) {
        guard let idx = mangas.firstIndex(where: { $0.id == mangaId }) else { return }
        mangas[idx].preferredReaderMode = mode
        saveMangas()
    }

    func updateNotes(for mangaId: String, notes: String) {
        guard let idx = mangas.firstIndex(where: { $0.id == mangaId }) else { return }
        mangas[idx].notes = notes
        saveMangas()
    }

    // MARK: - Chapters & Progress

    func chapters(for mangaId: String) -> [Chapter] {
        chaptersByMangaId[mangaId] ?? []
    }

    func unreadCount(for mangaId: String) -> Int {
        (chaptersByMangaId[mangaId] ?? []).filter { !$0.read }.count
    }

    func downloadedChapterCount(for mangaId: String) -> Int {
        let chs = chaptersByMangaId[mangaId] ?? []
        return chs.filter { isChapterDownloaded($0) }.count
    }

    func mergeRemoteChapters(_ remote: [Chapter], for mangaId: String) {
        let existing = Dictionary(
            (chaptersByMangaId[mangaId] ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var seenChapterIds = Set<String>()
        let uniqueRemote = remote.filter { seenChapterIds.insert($0.id).inserted }
        let merged: [Chapter] = uniqueRemote.map { ch in
            if let old = existing[ch.id] {
                var copy = ch
                copy.read = old.read
                copy.bookmark = old.bookmark
                copy.lastPageRead = old.lastPageRead
                if copy.totalPages == 0 { copy.totalPages = old.totalPages }
                if copy.localArchivePath == nil { copy.localArchivePath = old.localArchivePath }
                return copy
            }
            return ch
        }
        chaptersByMangaId[mangaId] = merged
        saveChapters()
    }

    func markChapter(_ chapterId: String, mangaId: String, read: Bool, lastPage: Int? = nil) {
        guard var list = chaptersByMangaId[mangaId],
              let idx = list.firstIndex(where: { $0.id == chapterId }) else { return }
        list[idx].read = read
        if let p = lastPage {
            list[idx].lastPageRead = p
        } else if read {
            list[idx].lastPageRead = 0
        }
        chaptersByMangaId[mangaId] = list
        saveChapters()
    }

    func markPreviousChaptersRead(below chapter: Chapter, mangaId: String) {
        guard var list = chaptersByMangaId[mangaId],
              let targetIdx = list.firstIndex(where: { $0.id == chapter.id }) else { return }
        // Chapters are ordered descending (newest first), so previous chapters have higher index
        for i in (targetIdx + 1)..<list.count {
            list[i].read = true
        }
        chaptersByMangaId[mangaId] = list
        saveChapters()
    }

    func toggleBookmark(_ chapterId: String, mangaId: String) {
        guard var list = chaptersByMangaId[mangaId],
              let idx = list.firstIndex(where: { $0.id == chapterId }) else { return }
        list[idx].bookmark.toggle()
        chaptersByMangaId[mangaId] = list
        saveChapters()
    }

    func recordReadingProgress(mangaId: String, chapterId: String, pageIndex: Int, totalPages: Int) {
        if var list = chaptersByMangaId[mangaId],
           let idx = list.firstIndex(where: { $0.id == chapterId }) {
            list[idx].lastPageRead = pageIndex
            if totalPages > 0 {
                list[idx].totalPages = totalPages
                if pageIndex >= totalPages - 1 {
                    list[idx].read = true
                }
            }
            chaptersByMangaId[mangaId] = list
            saveChapters()
        }

        guard !settings.incognitoMode else { return }

        let entryId = "\(mangaId):\(chapterId)"
        history.removeAll(where: { $0.id == entryId })
        history.insert(
            HistoryEntry(
                id: entryId,
                mangaId: mangaId,
                chapterId: chapterId,
                readAt: Date(),
                pageRead: pageIndex
            ),
            at: 0
        )
        if history.count > 500 {
            history = Array(history.prefix(500))
        }
        saveHistory()
    }

    func removeHistoryEntry(_ entry: HistoryEntry) {
        history.removeAll(where: { $0.id == entry.id })
        saveHistory()
    }

    func removeHistory(forMangaId mangaId: String) {
        history.removeAll(where: { $0.mangaId == mangaId })
        saveHistory()
    }

    func clearAllHistory() {
        history.removeAll()
        saveHistory()
    }

    func nextUnreadChapter(for mangaId: String) -> Chapter? {
        let list = chapters(for: mangaId)
        // list is newest first; read from oldest unread
        return list.reversed().first(where: { !$0.read }) ?? list.first
    }

    // MARK: - Updates Feed & Refresh

    var recentUpdates: [ChapterUpdateItem] {
        let libMap = Dictionary(libraryMangas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pairs: [ChapterUpdateItem] = []
        for (mId, chs) in chaptersByMangaId {
            guard let manga = libMap[mId] else { continue }
            for ch in chs.prefix(15) {
                pairs.append(ChapterUpdateItem(manga: manga, chapter: ch))
            }
        }
        return pairs.sorted {
            let d0 = $0.chapter.dateUpload ?? $0.chapter.dateFetch
            let d1 = $1.chapter.dateUpload ?? $1.chapter.dateFetch
            return d0 > d1
        }
    }

    func refreshLibraryUpdates() async {
        guard !isUpdatingLibrary else { return }
        isUpdatingLibrary = true
        defer { isUpdatingLibrary = false }

        for manga in libraryMangas {
            guard let src = source(for: manga.sourceId) else { continue }
            if let remoteChs = try? await src.fetchChapters(for: manga) {
                mergeRemoteChapters(remoteChs, for: manga.id)
            }
        }
    }

    // MARK: - Categories Management

    func addCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextId = (categories.map(\.id).max() ?? 0) + 1
        categories.append(MangaCategory(id: nextId, name: trimmed, order: categories.count))
        saveCategories()
    }

    func deleteCategory(_ category: MangaCategory) {
        categories.removeAll(where: { $0.id == category.id })
        for idx in mangas.indices {
            mangas[idx].categoryIds.removeAll(where: { $0 == category.id })
        }
        saveCategories()
        saveMangas()
    }

    // MARK: - Offline Chapter Downloads

    func chapterDownloadFolder(for chapter: Chapter) -> URL {
        let safeId = chapter.id
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
        return downloadsDirectory.appendingPathComponent(safeId, isDirectory: true)
    }

    func isChapterDownloaded(_ chapter: Chapter) -> Bool {
        if let localArch = chapter.localArchivePath, FileManager.default.fileExists(atPath: localArch) {
            return true
        }
        let dir = chapterDownloadFolder(for: chapter)
        let doneMarker = dir.appendingPathComponent(".complete")
        return FileManager.default.fileExists(atPath: doneMarker.path)
    }

    func offlinePages(for chapter: Chapter) -> [ReaderPage]? {
        let dir = chapterDownloadFolder(for: chapter)
        let doneMarker = dir.appendingPathComponent(".complete")
        guard FileManager.default.fileExists(atPath: doneMarker.path) else { return nil }
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []).sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        guard !files.isEmpty else { return nil }
        return files.enumerated().map { idx, fileURL in
            ReaderPage(index: idx, imageUrl: nil, localFileUrl: fileURL, headers: [:])
        }
    }

    func downloadChapter(_ chapter: Chapter, manga: Manga) {
        guard !isChapterDownloaded(chapter) else { return }
        guard downloads[chapter.id]?.state != .downloading else { return }
        guard let src = source(for: manga.sourceId) else { return }

        downloads[chapter.id] = DownloadTaskItem(
            mangaId: manga.id,
            mangaTitle: manga.title,
            chapterId: chapter.id,
            chapterName: chapter.name,
            progress: 0,
            totalPages: max(1, chapter.totalPages),
            downloadedPages: 0,
            state: .downloading
        )

        let targetDir = chapterDownloadFolder(for: chapter)
        Task {
            do {
                try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
                let pages = try await src.fetchPages(for: chapter, manga: manga)
                guard !pages.isEmpty else {
                    throw SourceError.emptyResponse
                }

                downloads[chapter.id]?.totalPages = pages.count

                for page in pages {
                    guard let urlStr = page.imageUrl, let url = URL(string: urlStr) else { continue }
                    var req = URLRequest(url: url, timeoutInterval: 30)
                    req.setValue("Mihon-iOS/0.19.0", forHTTPHeaderField: "User-Agent")
                    for (k, v) in page.headers {
                        req.setValue(v, forHTTPHeaderField: k)
                    }
                    let (data, _) = try await URLSession.shared.data(for: req)
                    let ext = (url.pathExtension.isEmpty ? "jpg" : url.pathExtension)
                    let fileName = String(format: "%04d.%@", page.index, ext)
                    try data.write(to: targetDir.appendingPathComponent(fileName), options: .atomic)

                    let doneCount = page.index + 1
                    downloads[chapter.id]?.downloadedPages = doneCount
                    downloads[chapter.id]?.progress = Double(doneCount) / Double(pages.count)
                }

                try Data("ok".utf8).write(to: targetDir.appendingPathComponent(".complete"), options: .atomic)
                downloads[chapter.id]?.state = .downloaded
                downloads[chapter.id]?.progress = 1.0
            } catch {
                downloads[chapter.id]?.state = .failed
                downloads[chapter.id]?.errorMessage = error.localizedDescription
            }
        }
    }

    func deleteDownloadedChapter(_ chapter: Chapter) {
        let dir = chapterDownloadFolder(for: chapter)
        try? FileManager.default.removeItem(at: dir)
        downloads.removeValue(forKey: chapter.id)
    }

    // MARK: - Import External Files (.cbz / .zip / .tachibk)

    func handleIncomingFile(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        let ext = url.pathExtension.lowercased()
        if ext == "tachibk" || url.lastPathComponent.lowercased().hasSuffix(".proto.gz") {
            if let data = try? Data(contentsOf: url) {
                let count = restoreTachibkBackup(data)
                statusBannerMessage = count > 0
                    ? "Restored \(count) manga from Mihon backup."
                    : "Could not parse .tachibk backup file."
            }
        } else if ext == "cbz" || ext == "zip" {
            let dest = localSource.rootFolderURL.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                let scanned = localSource.scanLocalMangas()
                for m in scanned where m.remoteUrl == url.lastPathComponent {
                    var fav = m
                    fav.inLibrary = true
                    fav.dateAdded = Date()
                    _ = upsertManga(fav)
                    Task {
                        if let chs = try? await localSource.fetchChapters(for: fav) {
                            mergeRemoteChapters(chs, for: fav.id)
                        }
                    }
                }
                statusBannerMessage = "Imported \(url.lastPathComponent) into Library."
            } catch {
                statusBannerMessage = "Failed to import archive: \(error.localizedDescription)"
            }
        }
    }

    func restoreTachibkBackup(_ data: Data) -> Int {
        guard let snap = TachibkCodec.decodeBackup(data) else { return 0 }

        for cat in snap.categories {
            if !categories.contains(where: { $0.id == cat.id || $0.name == cat.name }) {
                categories.append(cat)
            }
        }
        saveCategories()

        var imported = 0
        for incoming in snap.mangas {
            if let idx = mangas.firstIndex(where: { $0.id == incoming.id }) {
                mangas[idx].inLibrary = incoming.inLibrary || mangas[idx].inLibrary
                mangas[idx].categoryIds = incoming.categoryIds
            } else {
                mangas.append(incoming)
            }
            if let chs = snap.chaptersByMangaId[incoming.id], !chs.isEmpty {
                mergeRemoteChapters(chs, for: incoming.id)
            }
            imported += 1
        }
        saveMangas()

        for h in snap.history where !history.contains(where: { $0.id == h.id }) {
            history.append(h)
        }
        history.sort { $0.readAt > $1.readAt }
        saveHistory()

        return imported
    }

    func createBackupFileURL() -> URL? {
        guard let data = TachibkCodec.encodeBackup(
            mangas: mangas,
            chaptersByMangaId: chaptersByMangaId,
            categories: categories
        ) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let fileName = "mihon_ios_\(formatter.string(from: Date())).tachibk"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            return nil
        }
    }

    // MARK: - Disk Persistence

    private func loadAll() {
        let decoder = JSONDecoder()
        if let d = try? Data(contentsOf: persistenceDirectory.appendingPathComponent("settings.json")),
           let s = try? decoder.decode(AppSettings.self, from: d) {
            self.settings = s
        }
        if let d = try? Data(contentsOf: persistenceDirectory.appendingPathComponent("mangas.json")),
           let m = try? decoder.decode([Manga].self, from: d) {
            self.mangas = m
        }
        if let d = try? Data(contentsOf: persistenceDirectory.appendingPathComponent("chapters.json")),
           let c = try? decoder.decode([String: [Chapter]].self, from: d) {
            self.chaptersByMangaId = c
        }
        if let d = try? Data(contentsOf: persistenceDirectory.appendingPathComponent("categories.json")),
           let cats = try? decoder.decode([MangaCategory].self, from: d) {
            self.categories = cats
        }
        if let d = try? Data(contentsOf: persistenceDirectory.appendingPathComponent("history.json")),
           let h = try? decoder.decode([HistoryEntry].self, from: d) {
            self.history = h
        }
    }

    private func saveSettings() { persist(settings, to: "settings.json") }
    private func saveMangas() { persist(mangas, to: "mangas.json") }
    private func saveChapters() { persist(chaptersByMangaId, to: "chapters.json") }
    private func saveCategories() { persist(categories, to: "categories.json") }
    private func saveHistory() { persist(history, to: "history.json") }

    /// Coalesces bursts of saves and encodes off the main thread; encoding every chapter
    /// synchronously on each change stalled scrolling on older iPads.
    private func persist<T: Encodable>(_ value: T, to fileName: String) {
        let generation = (saveGenerations[fileName] ?? 0) + 1
        saveGenerations[fileName] = generation
        let fileURL = persistenceDirectory.appendingPathComponent(fileName)
        let queue = persistQueue
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self = self, self.saveGenerations[fileName] == generation else { return }
            queue.async {
                guard let data = try? JSONEncoder().encode(value) else { return }
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
}
