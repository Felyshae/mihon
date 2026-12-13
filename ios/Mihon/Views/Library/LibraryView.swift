import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore

    var onJumpToBrowse: () -> Void

    @State private var searchText = ""
    @State private var selectedCategoryId: Int64?
    @State private var showFilterSheet = false
    @State private var showFileImporter = false

    private var filteredMangas: [Manga] {
        var list = store.libraryMangas

        if let catId = selectedCategoryId {
            list = list.filter { $0.categoryIds.contains(catId) }
        }

        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.title.lowercased().contains(q)
                    || ($0.author?.lowercased().contains(q) ?? false)
                    || $0.genres.contains(where: { $0.lowercased().contains(q) })
            }
        }

        if store.settings.filterDownloadedOnly || store.settings.downloadedOnlyMode {
            list = list.filter { store.downloadedChapterCount(for: $0.id) > 0 || $0.sourceId == "local" }
        }
        if store.settings.filterUnreadOnly {
            list = list.filter { store.unreadCount(for: $0.id) > 0 }
        }
        if store.settings.filterCompletedOnly {
            list = list.filter { $0.status == .completed || $0.status == .publishingFinished }
        }

        let lastReadMap: [String: Date] = {
            var map: [String: Date] = [:]
            for h in store.history where map[h.mangaId] == nil {
                map[h.mangaId] = h.readAt
            }
            return map
        }()

        list.sort { a, b in
            let asc = store.settings.librarySortAscending
            switch store.settings.librarySortMode {
            case .alphabetical:
                let cmp = a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                return asc ? cmp : !cmp
            case .lastRead:
                let d0 = lastReadMap[a.id] ?? .distantPast
                let d1 = lastReadMap[b.id] ?? .distantPast
                return asc ? (d0 < d1) : (d0 > d1)
            case .lastUpdated:
                let d0 = a.lastUpdated ?? .distantPast
                let d1 = b.lastUpdated ?? .distantPast
                return asc ? (d0 < d1) : (d0 > d1)
            case .unreadCount:
                let u0 = store.unreadCount(for: a.id)
                let u1 = store.unreadCount(for: b.id)
                return asc ? (u0 < u1) : (u0 > u1)
            case .totalChapters:
                let c0 = store.chapters(for: a.id).count
                let c1 = store.chapters(for: b.id).count
                return asc ? (c0 < c1) : (c0 > c1)
            case .dateAdded:
                let d0 = a.dateAdded ?? .distantPast
                let d1 = b.dateAdded ?? .distantPast
                return asc ? (d0 < d1) : (d0 > d1)
            }
        }
        return list
    }

    private var gridColumns: [GridItem] {
        let count = max(2, min(5, store.settings.libraryColumnsPortrait))
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if !store.categories.isEmpty {
                    categoryTabs
                }

                if filteredMangas.isEmpty {
                    if store.libraryMangas.isEmpty {
                        MihonEmptyStateView(
                            kaomoji: "(･o･;)",
                            title: "Your library is empty",
                            subtitle: "Browse online sources like MangaDex, import local CBZ/ZIP files, or restore a Mihon .tachibk backup.",
                            actionTitle: "Browse Sources",
                            action: onJumpToBrowse
                        )
                    } else {
                        MihonEmptyStateView(
                            kaomoji: "(˘･_･˘)",
                            title: "No matching entries",
                            subtitle: "Try clearing your active search or library filters."
                        )
                    }
                } else if store.settings.libraryDisplayMode == .list {
                    List {
                        ForEach(filteredMangas) { manga in
                            NavigationLink(destination: MangaDetailView(manga: manga)) {
                                MangaCoverCard(
                                    manga: manga,
                                    headers: store.source(for: manga.sourceId)?.imageHeaders() ?? [:],
                                    displayMode: .list,
                                    unreadCount: store.settings.showUnreadBadge ? store.unreadCount(for: manga.id) : 0,
                                    downloadedCount: store.settings.showDownloadBadge ? store.downloadedChapterCount(for: manga.id) : 0
                                )
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable {
                        await store.refreshLibraryUpdates()
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            ForEach(filteredMangas) { manga in
                                NavigationLink(destination: MangaDetailView(manga: manga)) {
                                    MangaCoverCard(
                                        manga: manga,
                                        headers: store.source(for: manga.sourceId)?.imageHeaders() ?? [:],
                                        displayMode: store.settings.libraryDisplayMode,
                                        unreadCount: store.settings.showUnreadBadge ? store.unreadCount(for: manga.id) : 0,
                                        downloadedCount: store.settings.showDownloadBadge ? store.downloadedChapterCount(for: manga.id) : 0
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                    }
                    .refreshable {
                        await store.refreshLibraryUpdates()
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(text: $searchText, prompt: "Search library...")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Image(systemName: "plus.rectangle.on.folder")
                    }

                    Button {
                        showFilterSheet = true
                    } label: {
                        Image(systemName: hasActiveFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }

                    Button {
                        Task { await store.refreshLibraryUpdates() }
                    } label: {
                        if store.isUpdatingLibrary {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .sheet(isPresented: $showFilterSheet) {
                libraryDisplayAndFilterSheet
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for u in urls {
                        store.handleIncomingFile(url: u)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var hasActiveFilter: Bool {
        store.settings.filterDownloadedOnly || store.settings.filterUnreadOnly || store.settings.filterCompletedOnly
    }

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(title: "All", isSelected: selectedCategoryId == nil) {
                    selectedCategoryId = nil
                }
                ForEach(store.categories) { cat in
                    categoryChip(title: cat.name, isSelected: selectedCategoryId == cat.id) {
                        selectedCategoryId = cat.id
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
    }

    private var libraryDisplayAndFilterSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Filter")) {
                    Toggle("Downloaded", isOn: $store.settings.filterDownloadedOnly)
                    Toggle("Unread", isOn: $store.settings.filterUnreadOnly)
                    Toggle("Completed", isOn: $store.settings.filterCompletedOnly)
                }

                Section(header: Text("Sort")) {
                    Picker("Sort by", selection: $store.settings.librarySortMode) {
                        ForEach(LibrarySortMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    Toggle("Ascending Order", isOn: $store.settings.librarySortAscending)
                }

                Section(header: Text("Display")) {
                    Picker("Display Mode", selection: $store.settings.libraryDisplayMode) {
                        ForEach(LibraryDisplayMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    if store.settings.libraryDisplayMode != .list {
                        Stepper(
                            "Columns: \(store.settings.libraryColumnsPortrait)",
                            value: $store.settings.libraryColumnsPortrait,
                            in: 2...5
                        )
                    }

                    Toggle("Show Unread Badges", isOn: $store.settings.showUnreadBadge)
                    Toggle("Show Download Badges", isOn: $store.settings.showDownloadBadge)
                }
            }
            .navigationTitle("Display & Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showFilterSheet = false }
                }
            }
        }
    }
}
