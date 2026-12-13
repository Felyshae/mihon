import Foundation

enum MangaStatus: Int, Codable, CaseIterable {
    case unknown = 0
    case ongoing = 1
    case completed = 2
    case licensed = 3
    case publishingFinished = 4
    case cancelled = 5
    case onHiatus = 6

    var label: String {
        switch self {
        case .unknown: return "Unknown"
        case .ongoing: return "Ongoing"
        case .completed: return "Completed"
        case .licensed: return "Licensed"
        case .publishingFinished: return "Publishing Finished"
        case .cancelled: return "Cancelled"
        case .onHiatus: return "On Hiatus"
        }
    }

    var systemImage: String {
        switch self {
        case .ongoing: return "clock"
        case .completed, .publishingFinished: return "checkmark.circle"
        case .onHiatus: return "pause.circle"
        case .cancelled: return "xmark.circle"
        case .licensed: return "checkmark.seal"
        case .unknown: return "questionmark.circle"
        }
    }
}

enum ReaderMode: String, Codable, CaseIterable, Identifiable {
    case pagerRTL = "Paged (Right to Left)"
    case pagerLTR = "Paged (Left to Right)"
    case pagerVertical = "Paged (Vertical)"
    case webtoon = "Webtoon (Continuous)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .pagerRTL: return "RTL"
        case .pagerLTR: return "LTR"
        case .pagerVertical: return "Vertical"
        case .webtoon: return "Webtoon"
        }
    }
}

enum LibraryDisplayMode: String, Codable, CaseIterable, Identifiable {
    case compactGrid = "Compact Grid"
    case comfortableGrid = "Comfortable Grid"
    case list = "List"

    var id: String { rawValue }
}

enum LibrarySortMode: String, Codable, CaseIterable, Identifiable {
    case alphabetical = "Alphabetical"
    case lastRead = "Last Read"
    case lastUpdated = "Last Updated"
    case unreadCount = "Unread Count"
    case totalChapters = "Total Chapters"
    case dateAdded = "Date Added"

    var id: String { rawValue }
}

struct MangaCategory: Identifiable, Codable, Hashable {
    var id: Int64
    var name: String
    var order: Int
}

struct Manga: Identifiable, Codable, Hashable {
    var id: String
    var sourceId: String
    var remoteUrl: String
    var title: String
    var author: String?
    var artist: String?
    var synopsis: String?
    var genres: [String]
    var status: MangaStatus
    var thumbnailUrl: String?
    var inLibrary: Bool
    var dateAdded: Date?
    var lastUpdated: Date?
    var categoryIds: [Int64]
    var preferredReaderMode: ReaderMode?
    var notes: String
    var numericSourceId: Int64

    init(
        id: String,
        sourceId: String,
        remoteUrl: String,
        title: String,
        author: String? = nil,
        artist: String? = nil,
        synopsis: String? = nil,
        genres: [String] = [],
        status: MangaStatus = .unknown,
        thumbnailUrl: String? = nil,
        inLibrary: Bool = false,
        dateAdded: Date? = nil,
        lastUpdated: Date? = nil,
        categoryIds: [Int64] = [],
        preferredReaderMode: ReaderMode? = nil,
        notes: String = "",
        numericSourceId: Int64 = 0
    ) {
        self.id = id
        self.sourceId = sourceId
        self.remoteUrl = remoteUrl
        self.title = title
        self.author = author
        self.artist = artist
        self.synopsis = synopsis
        self.genres = genres
        self.status = status
        self.thumbnailUrl = thumbnailUrl
        self.inLibrary = inLibrary
        self.dateAdded = dateAdded
        self.lastUpdated = lastUpdated
        self.categoryIds = categoryIds
        self.preferredReaderMode = preferredReaderMode
        self.notes = notes
        self.numericSourceId = numericSourceId
    }
}

struct Chapter: Identifiable, Codable, Hashable {
    var id: String
    var mangaId: String
    var remoteUrl: String
    var name: String
    var chapterNumber: Double
    var volume: String?
    var scanlator: String?
    var language: String?
    var dateUpload: Date?
    var dateFetch: Date
    var read: Bool
    var bookmark: Bool
    var lastPageRead: Int
    var totalPages: Int
    var sourceOrder: Int
    var localArchivePath: String?

    init(
        id: String,
        mangaId: String,
        remoteUrl: String,
        name: String,
        chapterNumber: Double = -1,
        volume: String? = nil,
        scanlator: String? = nil,
        language: String? = nil,
        dateUpload: Date? = nil,
        dateFetch: Date = Date(),
        read: Bool = false,
        bookmark: Bool = false,
        lastPageRead: Int = 0,
        totalPages: Int = 0,
        sourceOrder: Int = 0,
        localArchivePath: String? = nil
    ) {
        self.id = id
        self.mangaId = mangaId
        self.remoteUrl = remoteUrl
        self.name = name
        self.chapterNumber = chapterNumber
        self.volume = volume
        self.scanlator = scanlator
        self.language = language
        self.dateUpload = dateUpload
        self.dateFetch = dateFetch
        self.read = read
        self.bookmark = bookmark
        self.lastPageRead = lastPageRead
        self.totalPages = totalPages
        self.sourceOrder = sourceOrder
        self.localArchivePath = localArchivePath
    }
}

struct ReaderPage: Identifiable, Hashable {
    var index: Int
    var imageUrl: String?
    var localFileUrl: URL?
    var archivePath: String?
    var archiveEntryName: String?
    var headers: [String: String]

    var id: Int { index }
}

struct HistoryEntry: Identifiable, Codable, Hashable {
    var id: String
    var mangaId: String
    var chapterId: String
    var readAt: Date
    var pageRead: Int
}

struct DownloadTaskItem: Identifiable, Codable, Hashable {
    enum State: String, Codable {
        case queued
        case downloading
        case downloaded
        case failed
    }

    var id: String { chapterId }
    var mangaId: String
    var mangaTitle: String
    var chapterId: String
    var chapterName: String
    var progress: Double
    var totalPages: Int
    var downloadedPages: Int
    var state: State
    var errorMessage: String?
}

struct CustomCatalogSourceConfig: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var baseUrl: String
    var language: String
}

struct AppSettings: Codable {
    var themePreset: MihonThemePreset = .mihonBlue
    var appearanceMode: AppearanceMode = .system
    var pureBlackDark: Bool = false
    var defaultReaderMode: ReaderMode = .pagerRTL
    var keepScreenOn: Bool = true
    var showPageNumber: Bool = true
    var tapZonesEnabled: Bool = true
    var cropBorders: Bool = false
    var readerBackgroundBlack: Bool = true
    var readerBrightnessFilter: Double = 0.0
    var incognitoMode: Bool = false
    var downloadedOnlyMode: Bool = false
    var biometricLockEnabled: Bool = false
    var libraryDisplayMode: LibraryDisplayMode = .comfortableGrid
    var libraryColumnsPortrait: Int = 3
    var librarySortMode: LibrarySortMode = .alphabetical
    var librarySortAscending: Bool = true
    var filterDownloadedOnly: Bool = false
    var filterUnreadOnly: Bool = false
    var filterCompletedOnly: Bool = false
    var showUnreadBadge: Bool = true
    var showDownloadBadge: Bool = true
    var mangaDexLanguages: [String] = ["en", "id"]
    var mangaDexDataSaver: Bool = false
    var showNsfwSources: Bool = false
    var suwayomiServerUrl: String = ""
    var suwayomiUsername: String = ""
    var suwayomiPassword: String = ""
    var customSources: [CustomCatalogSourceConfig] = []
}

struct SourceDescriptor: Identifiable, Hashable {
    var id: String
    var numericId: Int64
    var name: String
    var language: String
    var iconUrl: String?
    var isLocal: Bool
    var isSuwayomi: Bool
    var supportsLatest: Bool
}

struct MangaPageResult {
    var mangas: [Manga]
    var hasNextPage: Bool
}
