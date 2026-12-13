import SwiftUI
import UniformTypeIdentifiers

struct GlobalSearchGroup: Identifiable {
    let source: MangaSource
    let mangas: [Manga]
    var id: String { source.descriptor.id }
}

struct SourceRowBox: Identifiable {
    let source: MangaSource
    var id: String { source.descriptor.id }
}

struct BrowseView: View {
    @EnvironmentObject private var store: LibraryStore

    enum BrowseTab: String, CaseIterable, Identifiable {
        case sources = "Sources"
        case extensions = "Extensions Bridge"
        case globalSearch = "Global Search"
        var id: String { rawValue }
    }

    @State private var selectedTab: BrowseTab = .sources
    @State private var globalQuery = ""
    @State private var globalResults: [GlobalSearchGroup] = []
    @State private var isGlobalSearching = false
    @State private var showArchiveImporter = false
    @State private var isTestingSuwayomi = false

    private var builtInSourceBoxes: [SourceRowBox] {
        var list: [SourceRowBox] = []
        if let md = store.mangaDexSource { list.append(SourceRowBox(source: md)) }
        if let loc = store.localSource { list.append(SourceRowBox(source: loc)) }
        return list
    }

    private var suwayomiSourceBoxes: [SourceRowBox] {
        store.suwayomiSources.map { SourceRowBox(source: $0) }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Browse Tab", selection: $selectedTab) {
                    ForEach(BrowseTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                switch selectedTab {
                case .sources:
                    sourcesList
                case .extensions:
                    suwayomiBridgeView
                case .globalSearch:
                    globalSearchView
                }
            }
            .navigationTitle("Browse")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showArchiveImporter = true
                    } label: {
                        Label("Import CBZ/ZIP", systemImage: "doc.badge.plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showArchiveImporter,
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

    private var sourcesList: some View {
        List {
            Section(header: Text("Built-in & Local Sources")) {
                ForEach(builtInSourceBoxes) { box in
                    sourceRow(box.source)
                }
            }

            if !suwayomiSourceBoxes.isEmpty {
                Section(header: Text("Suwayomi Server Extensions (\(suwayomiSourceBoxes.count))")) {
                    ForEach(suwayomiSourceBoxes) { box in
                        sourceRow(box.source)
                    }
                }
            } else {
                Section(footer: Text("Want to use Keiyoushi / Mihon Android .apk extensions on iOS? Connect a Suwayomi Server in the 'Extensions Bridge' tab above.")) {
                    EmptyView()
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func sourceRow(_ src: MangaSource) -> some View {
        NavigationLink(destination: SourceCatalogView(source: src)) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 40, height: 40)

                    if src.descriptor.isLocal {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.accentColor)
                    } else if let icon = src.descriptor.iconUrl {
                        MihonAsyncImage(urlString: icon, headers: src.imageHeaders(), contentMode: .fit)
                            .frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    } else {
                        Image(systemName: "globe")
                            .foregroundColor(.accentColor)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(src.descriptor.name)
                        .font(.subheadline.weight(.semibold))
                    Text(src.descriptor.language)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 3)
        }
    }

    private var suwayomiBridgeView: some View {
        Form {
            Section(
                header: Text("Suwayomi / Tachidesk Extension Bridge"),
                footer: Text("Because iOS cannot execute Android Dalvik DEX (.apk) extensions directly, connecting Mihon iOS to a self-hosted Suwayomi Server lets you browse and read from all 1,000+ Mihon/Keiyoushi Android extensions natively.")
            ) {
                TextField("Server URL (e.g. http://192.168.1.10:4567)", text: $store.settings.suwayomiServerUrl)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                TextField("Username (Optional Basic Auth)", text: $store.settings.suwayomiUsername)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                SecureField("Password (Optional)", text: $store.settings.suwayomiPassword)

                Button {
                    isTestingSuwayomi = true
                    Task {
                        await store.refreshSuwayomiSources()
                        isTestingSuwayomi = false
                    }
                } label: {
                    HStack {
                        Text("Sync Suwayomi Extensions")
                        Spacer()
                        if isTestingSuwayomi {
                            ProgressView()
                        } else {
                            Text("\(store.suwayomiSources.count) loaded")
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section(header: Text("MangaDex Preferences")) {
                ForEach(["en", "id", "ja", "es", "pt-br", "fr", "zh"], id: \.self) { lang in
                    let enabled = store.settings.mangaDexLanguages.contains(lang)
                    Button {
                        if enabled {
                            if store.settings.mangaDexLanguages.count > 1 {
                                store.settings.mangaDexLanguages.removeAll(where: { $0 == lang })
                            }
                        } else {
                            store.settings.mangaDexLanguages.append(lang)
                        }
                    } label: {
                        HStack {
                            Text("Chapter Language: \(lang.uppercased())")
                                .foregroundColor(.primary)
                            Spacer()
                            if enabled {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }

                Toggle("MangaDex Data Saver", isOn: $store.settings.mangaDexDataSaver)
                Toggle("Show 18+ / NSFW Content", isOn: $store.settings.showNsfwSources)
            }
        }
    }

    private var globalSearchView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search across all sources...", text: $globalQuery)
                    .submitLabel(.search)
                    .onSubmit {
                        Task { await runGlobalSearch() }
                    }
                if !globalQuery.isEmpty {
                    Button {
                        globalQuery = ""
                        globalResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(10)
            .background(Color.secondary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if isGlobalSearching {
                Spacer()
                ProgressView("Searching all active sources...")
                Spacer()
            } else if globalResults.isEmpty {
                MihonEmptyStateView(
                    kaomoji: "(･o･;)",
                    title: "Global Search",
                    subtitle: "Enter a manga title above and press Search to query MangaDex, Local files, and any connected Suwayomi sources simultaneously."
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(globalResults) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(group.source.descriptor.name)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(group.mangas.count) results")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(group.mangas) { item in
                                            let stored = store.manga(withId: item.id) ?? item
                                            NavigationLink(destination: MangaDetailView(manga: stored)) {
                                                MangaCoverCard(
                                                    manga: stored,
                                                    headers: group.source.imageHeaders(),
                                                    displayMode: .comfortableGrid,
                                                    showInLibraryBadge: true
                                                )
                                                .frame(width: 118)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private func runGlobalSearch() async {
        let q = globalQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isGlobalSearching = true
        globalResults = []

        for src in store.allSources.prefix(12) {
            if let page = try? await src.search(query: q, page: 1), !page.mangas.isEmpty {
                globalResults.append(GlobalSearchGroup(source: src, mangas: page.mangas))
            }
        }
        isGlobalSearching = false
    }
}
