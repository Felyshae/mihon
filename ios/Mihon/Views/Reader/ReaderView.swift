import SwiftUI
import UIKit

struct ReaderSessionContext: Identifiable {
    let manga: Manga
    let initialChapter: Chapter
    var id: String { "\(manga.id)::\(initialChapter.id)" }
}

struct ReaderView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let manga: Manga
    @State private var currentChapter: Chapter
    @State private var pages: [ReaderPage] = []
    @State private var currentPageIndex: Int = 0
    @State private var isLoadingPages = true
    @State private var errorMessage: String?
    @State private var showHUD = false
    @State private var showSettingsSheet = false
    @State private var activeMode: ReaderMode = .pagerRTL
    @State private var sliderValue: Double = 0
    @State private var progressSaveTask: Task<Void, Never>?
    @State private var prefetchTask: Task<Void, Never>?

    init(manga: Manga, chapter: Chapter) {
        self.manga = manga
        self._currentChapter = State(initialValue: chapter)
        self._currentPageIndex = State(initialValue: max(0, chapter.lastPageRead))
    }

    private var allChapters: [Chapter] {
        store.chapters(for: manga.id)
    }

    // Chapters are sorted descending (newest at index 0), so previous chapter is index + 1 and next is index - 1
    private var previousChapter: Chapter? {
        guard let idx = allChapters.firstIndex(where: { $0.id == currentChapter.id }),
              idx + 1 < allChapters.count else { return nil }
        return allChapters[idx + 1]
    }

    private var nextChapter: Chapter? {
        guard let idx = allChapters.firstIndex(where: { $0.id == currentChapter.id }),
              idx - 1 >= 0 else { return nil }
        return allChapters[idx - 1]
    }

    var body: some View {
        ZStack {
            (store.settings.readerBackgroundBlack ? Color.black : Color(white: 0.95))
                .ignoresSafeArea()

            if isLoadingPages {
                VStack(spacing: 14) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.2)
                    Text("Loading \(currentChapter.name)...")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                }
            } else if let err = errorMessage {
                VStack(spacing: 14) {
                    Text("(>_<)")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(.gray)
                    Text(err)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    HStack(spacing: 12) {
                        Button("Close") { dismiss() }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.16))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        Button("Retry") {
                            Task { await loadPages(resetPage: false) }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                }
            } else if !pages.isEmpty {
                readerBody
            }

            if store.settings.readerBrightnessFilter > 0.01 {
                Color.black
                    .opacity(min(0.75, store.settings.readerBrightnessFilter))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if store.settings.showPageNumber && !showHUD && !pages.isEmpty {
                VStack {
                    Spacer()
                    Text("\(currentPageIndex + 1) / \(pages.count)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.6))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .padding(.bottom, 10)
                }
                .allowsHitTesting(false)
            }

            if showHUD {
                hudOverlay
                    .transition(.opacity)
            }
        }
        .statusBar(hidden: !showHUD)
        .onAppear {
            let latestManga = store.manga(withId: manga.id) ?? manga
            activeMode = latestManga.preferredReaderMode ?? store.settings.defaultReaderMode
            if store.settings.keepScreenOn {
                UIApplication.shared.isIdleTimerDisabled = true
            }
            Task { await loadPages(resetPage: false) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            progressSaveTask?.cancel()
            prefetchTask?.cancel()
            flushReadingProgressNow()
        }
        .onChange(of: currentPageIndex) { newIdx in
            sliderValue = Double(newIdx)
            scheduleReadingProgressSave(pageIndex: newIdx)
            prefetchUpcomingPages(from: newIdx)
        }
        .sheet(isPresented: $showSettingsSheet) {
            readerQuickSettingsSheet
        }
    }

    @ViewBuilder
    private var readerBody: some View {
        switch activeMode {
        case .webtoon:
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(pages) { page in
                            LoadedReaderPageCell(
                                page: page,
                                isWebtoon: true,
                                onTapZone: { _, _ in
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        showHUD.toggle()
                                    }
                                }
                            )
                            .id(page.index)
                            .onAppear {
                                currentPageIndex = page.index
                            }
                        }

                        chapterTransitionFooter
                    }
                }
                .onAppear {
                    if currentPageIndex > 0 && currentPageIndex < pages.count {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            proxy.scrollTo(currentPageIndex, anchor: .top)
                        }
                    }
                }
            }

        case .pagerVertical:
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 12) {
                        ForEach(pages) { page in
                            LoadedReaderPageCell(
                                page: page,
                                isWebtoon: true,
                                onTapZone: { loc, size in
                                    handleTap(at: loc, in: size)
                                }
                            )
                            .id(page.index)
                            .onAppear {
                                currentPageIndex = page.index
                            }
                        }
                        chapterTransitionFooter
                    }
                }
                .onAppear {
                    if currentPageIndex > 0 && currentPageIndex < pages.count {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            proxy.scrollTo(currentPageIndex, anchor: .top)
                        }
                    }
                }
            }

        case .pagerLTR, .pagerRTL:
            let isRTL = (activeMode == .pagerRTL)
            TabView(selection: $currentPageIndex) {
                ForEach(pages) { page in
                    LoadedReaderPageCell(
                        page: page,
                        isWebtoon: false,
                        onTapZone: { loc, size in
                            handleTap(at: loc, in: size)
                        }
                    )
                    .scaleEffect(x: isRTL ? -1 : 1, y: 1)
                    .tag(page.index)
                    .ignoresSafeArea()
                }
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .scaleEffect(x: isRTL ? -1 : 1, y: 1)
            .ignoresSafeArea()
        }
    }

    private var chapterTransitionFooter: some View {
        VStack(spacing: 12) {
            Text("Finished: \(currentChapter.name)")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)

            if let next = nextChapter {
                Button {
                    switchToChapter(next)
                } label: {
                    Label("Next: \(next.name)", systemImage: "arrow.right.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            } else {
                Text("No next chapter")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(Color.black)
    }

    private var hudOverlay: some View {
        VStack {
            // Top Bar
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(manga.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(currentChapter.name)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    store.toggleBookmark(currentChapter.id, mangaId: manga.id)
                    currentChapter.bookmark.toggle()
                } label: {
                    Image(systemName: currentChapter.bookmark ? "bookmark.fill" : "bookmark")
                        .foregroundColor(currentChapter.bookmark ? .accentColor : .white)
                        .frame(width: 36, height: 36)
                }

                Button {
                    showSettingsSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.86).ignoresSafeArea(edges: .top))

            Spacer()

            // Bottom Bar
            VStack(spacing: 12) {
                if pages.count > 1 {
                    HStack(spacing: 10) {
                        Button {
                            if let prev = previousChapter {
                                switchToChapter(prev)
                            }
                        } label: {
                            Image(systemName: "backward.end.fill")
                                .foregroundColor(previousChapter != nil ? .white : .gray.opacity(0.4))
                                .frame(width: 36, height: 36)
                        }
                        .disabled(previousChapter == nil)

                        Text("\(currentPageIndex + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)
                            .frame(width: 30)

                        Slider(
                            value: $sliderValue,
                            in: 0...Double(max(1, pages.count - 1)),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing {
                                    currentPageIndex = Int(sliderValue.rounded())
                                }
                            }
                        )
                        .environment(\.layoutDirection, activeMode == .pagerRTL ? .rightToLeft : .leftToRight)

                        Text("\(pages.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)
                            .frame(width: 30)

                        Button {
                            if let next = nextChapter {
                                switchToChapter(next)
                            }
                        } label: {
                            Image(systemName: "forward.end.fill")
                                .foregroundColor(nextChapter != nil ? .white : .gray.opacity(0.4))
                                .frame(width: 36, height: 36)
                        }
                        .disabled(nextChapter == nil)
                    }
                }

                HStack(spacing: 8) {
                    ForEach(ReaderMode.allCases) { mode in
                        Button {
                            activeMode = mode
                            store.setPreferredReaderMode(for: manga.id, mode: mode)
                        } label: {
                            Text(mode.shortName)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(activeMode == mode ? Color.accentColor : Color.white.opacity(0.14))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.86).ignoresSafeArea(edges: .bottom))
        }
    }

    private var readerQuickSettingsSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Reading Mode (This Manga)")) {
                    Picker("Mode", selection: $activeMode) {
                        ForEach(ReaderMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .onChange(of: activeMode) { newMode in
                        store.setPreferredReaderMode(for: manga.id, mode: newMode)
                    }
                }

                Section(header: Text("Display & Controls")) {
                    Toggle("Show Page Number", isOn: $store.settings.showPageNumber)
                    Toggle("Tap Zones to Turn Page", isOn: $store.settings.tapZonesEnabled)
                    Toggle("Keep Screen On", isOn: $store.settings.keepScreenOn)
                        .onChange(of: store.settings.keepScreenOn) { keep in
                            UIApplication.shared.isIdleTimerDisabled = keep
                        }
                    Toggle("Black Background", isOn: $store.settings.readerBackgroundBlack)

                    VStack(alignment: .leading) {
                        Text("Dimming Filter: \(Int(store.settings.readerBrightnessFilter * 100))%")
                            .font(.subheadline)
                        Slider(value: $store.settings.readerBrightnessFilter, in: 0...0.75)
                    }
                }
            }
            .navigationTitle("Reader Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showSettingsSheet = false }
                }
            }
        }
    }

    private func handleTap(at point: CGPoint, in size: CGSize) {
        guard store.settings.tapZonesEnabled, size.width > 0 else {
            withAnimation(.easeInOut(duration: 0.18)) { showHUD.toggle() }
            return
        }
        let xRatio = point.x / size.width
        if xRatio < 0.30 {
            // Left tap zone
            if activeMode == .pagerRTL {
                advancePage(delta: 1)
            } else {
                advancePage(delta: -1)
            }
        } else if xRatio > 0.70 {
            // Right tap zone
            if activeMode == .pagerRTL {
                advancePage(delta: -1)
            } else {
                advancePage(delta: 1)
            }
        } else {
            withAnimation(.easeInOut(duration: 0.18)) { showHUD.toggle() }
        }
    }

    private func advancePage(delta: Int) {
        let nextIdx = currentPageIndex + delta
        if nextIdx >= 0 && nextIdx < pages.count {
            withAnimation(.easeInOut(duration: 0.18)) {
                currentPageIndex = nextIdx
            }
        } else if nextIdx >= pages.count, let next = nextChapter {
            switchToChapter(next)
        } else if nextIdx < 0, let prev = previousChapter {
            switchToChapter(prev)
        }
    }

    private func switchToChapter(_ target: Chapter) {
        progressSaveTask?.cancel()
        prefetchTask?.cancel()
        flushReadingProgressNow()
        currentChapter = target
        currentPageIndex = 0
        sliderValue = 0
        Task { await loadPages(resetPage: true) }
    }

    private func scheduleReadingProgressSave(pageIndex: Int) {
        guard !pages.isEmpty else { return }
        progressSaveTask?.cancel()
        let chapterId = currentChapter.id
        let total = pages.count
        progressSaveTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            store.recordReadingProgress(
                mangaId: manga.id,
                chapterId: chapterId,
                pageIndex: pageIndex,
                totalPages: total
            )
        }
    }

    private func flushReadingProgressNow() {
        guard !pages.isEmpty else { return }
        store.recordReadingProgress(
            mangaId: manga.id,
            chapterId: currentChapter.id,
            pageIndex: currentPageIndex,
            totalPages: pages.count
        )
    }

    private func prefetchUpcomingPages(from index: Int) {
        guard !pages.isEmpty else { return }
        let start = index + 1
        guard start < pages.count else { return }
        let end = min(pages.count - 1, index + 3)
        let upcoming = Array(pages[start...end])
        prefetchTask?.cancel()
        prefetchTask = Task(priority: .utility) {
            for page in upcoming {
                if Task.isCancelled { return }
                _ = await ImageCacheManager.shared.image(
                    urlString: page.imageUrl,
                    localFileUrl: page.localFileUrl,
                    archivePath: page.archivePath,
                    archiveEntryName: page.archiveEntryName,
                    headers: page.headers,
                    isReaderPage: true
                )
            }
        }
    }

    private func loadPages(resetPage: Bool) async {
        isLoadingPages = true
        errorMessage = nil

        if let offline = store.offlinePages(for: currentChapter), !offline.isEmpty {
            pages = offline
            finalizePageSelection(resetPage: resetPage)
            isLoadingPages = false
            return
        }

        if store.settings.downloadedOnlyMode && manga.sourceId != "local" {
            errorMessage = "Downloaded-only mode is active and this chapter is not downloaded."
            isLoadingPages = false
            return
        }

        guard let src = store.source(for: manga.sourceId) else {
            errorMessage = "Source '\(manga.sourceId)' is not available. Configure Suwayomi Server or check source."
            isLoadingPages = false
            return
        }

        do {
            let fetched = try await src.fetchPages(for: currentChapter, manga: manga)
            if fetched.isEmpty {
                errorMessage = "No pages found for this chapter."
            } else {
                pages = fetched
                finalizePageSelection(resetPage: resetPage)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingPages = false
    }

    private func finalizePageSelection(resetPage: Bool) {
        if resetPage {
            currentPageIndex = 0
        } else {
            let saved = currentChapter.read ? 0 : currentChapter.lastPageRead
            currentPageIndex = min(max(0, saved), max(0, pages.count - 1))
        }
        sliderValue = Double(currentPageIndex)
        flushReadingProgressNow()
        prefetchUpcomingPages(from: currentPageIndex)
    }
}
