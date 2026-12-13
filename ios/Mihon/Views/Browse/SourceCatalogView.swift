import SwiftUI

struct SourceCatalogView: View {
    @EnvironmentObject private var store: LibraryStore
    let source: MangaSource

    enum FeedMode: String, CaseIterable, Identifiable {
        case popular = "Popular"
        case latest = "Latest"
        var id: String { rawValue }
    }

    @State private var feedMode: FeedMode = .popular
    @State private var searchQuery = ""
    @State private var activeQuery = ""
    @State private var mangas: [Manga] = []
    @State private var currentPage = 1
    @State private var hasNextPage = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(FeedMode.allCases) { mode in
                    if mode == .latest && !source.descriptor.supportsLatest {
                        EmptyView()
                    } else {
                        Button {
                            activeQuery = ""
                            searchQuery = ""
                            feedMode = mode
                            Task { await loadInitial() }
                        } label: {
                            Label(
                                mode.rawValue,
                                systemImage: mode == .popular ? "flame.fill" : "clock.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                (activeQuery.isEmpty && feedMode == mode)
                                    ? Color.accentColor
                                    : Color.secondary.opacity(0.14)
                            )
                            .foregroundColor(
                                (activeQuery.isEmpty && feedMode == mode) ? .white : .primary
                            )
                            .clipShape(Capsule())
                        }
                    }
                }
                if !activeQuery.isEmpty {
                    HStack(spacing: 4) {
                        Text("Search: \"\(activeQuery)\"")
                            .font(.caption.weight(.semibold))
                        Button {
                            activeQuery = ""
                            searchQuery = ""
                            Task { await loadInitial() }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if isLoading && mangas.isEmpty {
                Spacer()
                ProgressView("Loading \(source.descriptor.name)...")
                Spacer()
            } else if let err = errorMessage, mangas.isEmpty {
                MihonEmptyStateView(
                    kaomoji: "(>_<)",
                    title: "Could not load catalog",
                    subtitle: err,
                    actionTitle: "Retry"
                ) {
                    Task { await loadInitial() }
                }
            } else if mangas.isEmpty {
                MihonEmptyStateView(
                    kaomoji: "(･o･;)",
                    title: "No results found",
                    subtitle: source.descriptor.isLocal
                        ? "Place .cbz or .zip files inside Files > On My iPhone > Mihon > Local, or import via the + button."
                        : "Try a different search term."
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(mangas) { item in
                            let stored = store.manga(withId: item.id) ?? item
                            NavigationLink(destination: MangaDetailView(manga: stored)) {
                                MangaCoverCard(
                                    manga: stored,
                                    headers: source.imageHeaders(),
                                    displayMode: .comfortableGrid,
                                    showInLibraryBadge: true
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == mangas.last?.id && hasNextPage && !isLoading {
                                    Task { await loadNextPage() }
                                }
                            }
                        }
                    }
                    .padding(12)

                    if isLoading && !mangas.isEmpty {
                        ProgressView()
                            .padding(.vertical, 16)
                    }
                }
            }
        }
        .navigationTitle(source.descriptor.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: "Search \(source.descriptor.name)...")
        .onSubmit(of: .search) {
            activeQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { await loadInitial() }
        }
        .task {
            if mangas.isEmpty {
                await loadInitial()
            }
        }
    }

    private func loadInitial() async {
        currentPage = 1
        mangas = []
        hasNextPage = false
        await fetchPage(1)
    }

    private func loadNextPage() async {
        guard hasNextPage, !isLoading else { return }
        let next = currentPage + 1
        await fetchPage(next)
    }

    private func fetchPage(_ page: Int) async {
        isLoading = true
        errorMessage = nil
        do {
            let result: MangaPageResult
            if !activeQuery.isEmpty {
                result = try await source.search(query: activeQuery, page: page)
            } else if feedMode == .latest && source.descriptor.supportsLatest {
                result = try await source.fetchLatest(page: page)
            } else {
                result = try await source.fetchPopular(page: page)
            }
            currentPage = page
            let existingIds = Set(mangas.map(\.id))
            let uniqueNew = result.mangas.filter { !existingIds.contains($0.id) }
            mangas.append(contentsOf: uniqueNew)
            hasNextPage = result.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
