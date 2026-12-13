import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var searchText = ""
    @State private var activeReaderSession: ReaderSessionContext?
    @State private var showClearConfirm = false

    private var filteredHistory: [HistoryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.history }
        return store.history.filter { entry in
            guard let m = store.manga(withId: entry.mangaId) else { return false }
            return m.title.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationView {
            Group {
                if filteredHistory.isEmpty {
                    MihonEmptyStateView(
                        kaomoji: "Σ(ಠ_ಠ)",
                        title: "Nothing read recently",
                        subtitle: store.settings.incognitoMode
                            ? "Incognito mode is currently active — reading history is paused."
                            : "Chapters you read will appear here so you can jump right back in."
                    )
                } else {
                    List {
                        ForEach(filteredHistory) { entry in
                            if let manga = store.manga(withId: entry.mangaId) {
                                let chapter = store.chapters(for: manga.id).first(where: { $0.id == entry.chapterId })
                                historyRow(entry: entry, manga: manga, chapter: chapter)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("History")
            .searchable(text: $searchText, prompt: "Search history...")
            .toolbar {
                if !store.history.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
            }
            .confirmationDialog(
                "Clear all reading history?",
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear All History", role: .destructive) {
                    store.clearAllHistory()
                }
                Button("Cancel", role: .cancel) {}
            }
            .fullScreenCover(item: $activeReaderSession) { session in
                ReaderView(manga: session.manga, chapter: session.initialChapter)
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func historyRow(entry: HistoryEntry, manga: Manga, chapter: Chapter?) -> some View {
        HStack(spacing: 12) {
            NavigationLink(destination: MangaDetailView(manga: manga)) {
                HStack(spacing: 12) {
                    MihonAsyncImage(
                        urlString: manga.thumbnailUrl,
                        headers: store.source(for: manga.sourceId)?.imageHeaders() ?? [:]
                    )
                    .frame(width: 50, height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(manga.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .lineLimit(2)

                        if let ch = chapter {
                            Text("\(ch.name) • Page \(entry.pageRead + 1)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Text(Self.timeFormatter.string(from: entry.readAt))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()

            if let ch = chapter ?? store.nextUnreadChapter(for: manga.id) {
                Button {
                    activeReaderSession = ReaderSessionContext(manga: manga, initialChapter: ch)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.accentColor)
                        .frame(width: 34, height: 34)
                        .background(Color.accentColor.opacity(0.14))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.removeHistoryEntry(entry)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df
    }()
}
