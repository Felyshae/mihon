import SwiftUI

struct MangaDetailView: View {
    @EnvironmentObject private var store: LibraryStore

    let initialManga: Manga
    @State private var manga: Manga
    @State private var isLoading = false
    @State private var isSynopsisExpanded = false
    @State private var sortDescending = true
    @State private var filterUnreadOnly = false
    @State private var filterDownloadedOnly = false
    @State private var filterBookmarkedOnly = false
    private enum DetailSheet: String, Identifiable {
        case categories, notes, web, share
        var id: String { rawValue }
    }

    @State private var activeReaderSession: ReaderSessionContext?
    @State private var activeSheet: DetailSheet?
    @State private var draftNotes: String = ""

    init(manga: Manga) {
        self.initialManga = manga
        self._manga = State(initialValue: manga)
    }

    private var liveManga: Manga {
        store.manga(withId: manga.id) ?? manga
    }

    private var imageHeaders: [String: String] {
        store.source(for: liveManga.sourceId)?.imageHeaders() ?? [:]
    }

    private var chapters: [Chapter] {
        var list = store.chapters(for: liveManga.id)
        if filterUnreadOnly {
            list = list.filter { !$0.read }
        }
        if filterDownloadedOnly {
            list = list.filter { store.isChapterDownloaded($0) }
        }
        if filterBookmarkedOnly {
            list = list.filter { $0.bookmark }
        }
        if !sortDescending {
            list = list.reversed()
        }
        return list
    }

    private var webURL: URL? {
        if liveManga.remoteUrl.hasPrefix("http") {
            return URL(string: liveManga.remoteUrl)
        }
        if liveManga.sourceId == "mangadex" {
            let slug = liveManga.remoteUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return URL(string: "https://mangadex.org/\(slug)")
        }
        return nil
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            List {
                Section {
                    headerSection
                    actionButtonsBar
                    synopsisAndGenresSection
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)

                Section(header: chaptersHeader) {
                    if isLoading && chapters.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView("Fetching chapters...")
                                .padding(.vertical, 24)
                            Spacer()
                        }
                    } else if chapters.isEmpty {
                        Text("No chapters match current filter.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 16)
                    } else {
                        ForEach(chapters) { chapter in
                            chapterRow(chapter)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .refreshable {
                await refreshDetailsAndChapters()
            }

            if let targetChapter = store.nextUnreadChapter(for: liveManga.id) {
                Button {
                    activeReaderSession = ReaderSessionContext(manga: liveManga, initialChapter: targetChapter)
                } label: {
                    let hasStarted = store.chapters(for: liveManga.id).contains(where: { $0.read || $0.lastPageRead > 0 })
                    Label(hasStarted ? "Resume" : "Start", systemImage: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)
                }
                .padding(20)
            }
        }
        .navigationTitle(liveManga.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        sortDescending.toggle()
                    } label: {
                        Label(
                            sortDescending ? "Sort: Oldest First" : "Sort: Newest First",
                            systemImage: "arrow.up.arrow.down"
                        )
                    }

                    Toggle("Filter: Unread Only", isOn: $filterUnreadOnly)
                    Toggle("Filter: Downloaded Only", isOn: $filterDownloadedOnly)
                    Toggle("Filter: Bookmarked Only", isOn: $filterBookmarkedOnly)

                    Divider()

                    Button("Download Unread (Top 5)") {
                        let unread = store.chapters(for: liveManga.id).filter { !$0.read && !store.isChapterDownloaded($0) }
                        for ch in unread.suffix(5) {
                            store.downloadChapter(ch, manga: liveManga)
                        }
                    }

                    Button("Mark All as Read") {
                        for ch in store.chapters(for: liveManga.id) {
                            store.markChapter(ch.id, mangaId: liveManga.id, read: true)
                        }
                    }

                    Button("Mark All as Unread") {
                        for ch in store.chapters(for: liveManga.id) {
                            store.markChapter(ch.id, mangaId: liveManga.id, read: false)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task {
            if store.manga(withId: manga.id) == nil {
                manga = store.upsertManga(manga)
            }
            if store.chapters(for: liveManga.id).isEmpty || liveManga.synopsis == nil {
                await refreshDetailsAndChapters()
            }
        }
        .fullScreenCover(item: $activeReaderSession) { session in
            ReaderView(manga: session.manga, chapter: session.initialChapter)
                .environmentObject(store)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .categories:
                categoryPickerSheet
            case .notes:
                notesEditorSheet
            case .web:
                if let url = webURL {
                    SafariWebSheet(url: url)
                }
            case .share:
                let shareText = webURL?.absoluteString ?? liveManga.title
                ActivityShareSheet(items: [shareText])
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 14) {
            MihonAsyncImage(urlString: liveManga.thumbnailUrl, headers: imageHeaders)
                .frame(width: 105, height: 152)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(radius: 3)

            VStack(alignment: .leading, spacing: 6) {
                Text(liveManga.title)
                    .font(.headline)
                    .lineLimit(3)

                if let author = liveManga.author, !author.isEmpty {
                    Label(author, systemImage: "person")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                if let artist = liveManga.artist, !artist.isEmpty, artist != liveManga.author {
                    Label(artist, systemImage: "paintbrush")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    Image(systemName: liveManga.status.systemImage)
                    Text(liveManga.status.label)
                    Text("•")
                    Text(store.sourceName(for: liveManga.sourceId))
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            }
        }
        .padding(.top, 4)
    }

    private var actionButtonsBar: some View {
        HStack(spacing: 0) {
            actionBarButton(
                title: liveManga.inLibrary ? "In library" : "Add to library",
                icon: liveManga.inLibrary ? "heart.fill" : "heart",
                isActive: liveManga.inLibrary
            ) {
                if !liveManga.inLibrary && !store.categories.isEmpty {
                    store.toggleFavorite(liveManga)
                    activeSheet = .categories
                } else {
                    store.toggleFavorite(liveManga)
                }
            }

            if !store.categories.isEmpty && liveManga.inLibrary {
                actionBarButton(
                    title: "Categories",
                    icon: "folder",
                    isActive: !liveManga.categoryIds.isEmpty
                ) {
                    activeSheet = .categories
                }
            }

            actionBarButton(
                title: "Notes",
                icon: liveManga.notes.isEmpty ? "note.text" : "note.text.badge.plus",
                isActive: !liveManga.notes.isEmpty
            ) {
                draftNotes = liveManga.notes
                activeSheet = .notes
            }

            if webURL != nil {
                actionBarButton(title: "WebView", icon: "safari", isActive: false) {
                    activeSheet = .web
                }
            }

            actionBarButton(title: "Share", icon: "square.and.arrow.up", isActive: false) {
                activeSheet = .share
            }
        }
        .padding(.vertical, 4)
    }

    private func actionBarButton(
        title: String,
        icon: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundColor(isActive ? .accentColor : .secondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var synopsisAndGenresSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let desc = liveManga.synopsis, !desc.isEmpty {
                Text(desc)
                    .font(.subheadline)
                    .foregroundColor(.primary.opacity(0.88))
                    .lineLimit(isSynopsisExpanded ? nil : 3)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isSynopsisExpanded.toggle()
                        }
                    }

                Button(isSynopsisExpanded ? "Show less" : "Show more") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isSynopsisExpanded.toggle()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(.accentColor)
            }

            if !liveManga.genres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(liveManga.genres, id: \.self) { genre in
                            Text(genre)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
    }

    private var chaptersHeader: some View {
        HStack {
            Text("\(chapters.count) chapters")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            Spacer()
            if isLoading {
                ProgressView()
                    .scaleEffect(0.8)
            }
        }
    }

    private func chapterRow(_ chapter: Chapter) -> some View {
        HStack(spacing: 10) {
            Button {
                activeReaderSession = ReaderSessionContext(manga: liveManga, initialChapter: chapter)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if chapter.bookmark {
                            Image(systemName: "bookmark.fill")
                                .font(.caption2)
                                .foregroundColor(.accentColor)
                        }
                        Text(chapter.name)
                            .font(.subheadline.weight(chapter.read ? .regular : .medium))
                            .foregroundColor(chapter.read ? .secondary : .primary)
                            .lineLimit(2)
                    }

                    HStack(spacing: 6) {
                        if let date = chapter.dateUpload {
                            Text(Self.shortDateFormatter.string(from: date))
                        }
                        if chapter.lastPageRead > 0 && !chapter.read {
                            Text("• Page \(chapter.lastPageRead + 1)")
                                .foregroundColor(.accentColor)
                        }
                        if let scan = chapter.scanlator, !scan.isEmpty {
                            Text("• \(scan)")
                                .lineLimit(1)
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            downloadButton(for: chapter)
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .leading) {
            Button {
                store.toggleBookmark(chapter.id, mangaId: liveManga.id)
            } label: {
                Label("Bookmark", systemImage: chapter.bookmark ? "bookmark.slash" : "bookmark")
            }
            .tint(.indigo)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                store.markChapter(chapter.id, mangaId: liveManga.id, read: !chapter.read)
            } label: {
                Label(chapter.read ? "Unread" : "Read", systemImage: chapter.read ? "eye.slash" : "eye")
            }
            .tint(.accentColor)

            Button {
                store.markPreviousChaptersRead(below: chapter, mangaId: liveManga.id)
            } label: {
                Label("Read Previous", systemImage: "arrow.down.to.line")
            }
            .tint(.orange)
        }
    }

    @ViewBuilder
    private func downloadButton(for chapter: Chapter) -> some View {
        if liveManga.sourceId == "local" {
            Image(systemName: "internaldrive")
                .font(.caption)
                .foregroundColor(.secondary)
        } else if store.isChapterDownloaded(chapter) {
            Menu {
                Button(role: .destructive) {
                    store.deleteDownloadedChapter(chapter)
                } label: {
                    Label("Delete Download", systemImage: "trash")
                }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.green)
                    .frame(width: 34, height: 34)
            }
        } else if let task = store.downloads[chapter.id], task.state == .downloading {
            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.08, task.progress)))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 22, height: 22)
            .padding(6)
        } else {
            Button {
                store.downloadChapter(chapter, manga: liveManga)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 20))
                    .foregroundColor(.secondary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
    }

    private var categoryPickerSheet: some View {
        NavigationView {
            List {
                ForEach(store.categories) { cat in
                    let isSelected = liveManga.categoryIds.contains(cat.id)
                    Button {
                        var current = liveManga.categoryIds
                        if isSelected {
                            current.removeAll(where: { $0 == cat.id })
                        } else {
                            current.append(cat.id)
                        }
                        store.setCategories(for: liveManga.id, categoryIds: current)
                    } label: {
                        HStack {
                            Text(cat.name)
                                .foregroundColor(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Set Categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { activeSheet = nil }
                }
            }
        }
    }

    private var notesEditorSheet: some View {
        NavigationView {
            VStack {
                TextEditor(text: $draftNotes)
                    .padding(12)
            }
            .navigationTitle("Manga Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.updateNotes(for: liveManga.id, notes: draftNotes)
                        activeSheet = nil
                    }
                }
            }
        }
    }

    private func refreshDetailsAndChapters() async {
        guard let src = store.source(for: liveManga.sourceId) else { return }
        isLoading = true
        defer { isLoading = false }

        if let detailed = try? await src.fetchMangaDetails(liveManga) {
            manga = store.upsertManga(detailed)
        }
        if let remoteChs = try? await src.fetchChapters(for: liveManga) {
            store.mergeRemoteChapters(remoteChs, for: liveManga.id)
        }
    }

    private static let shortDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        return df
    }()
}
