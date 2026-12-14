import SwiftUI

private struct HistoryRowItem: Identifiable {
    let entry: HistoryEntry
    let manga: Manga
    let chapter: Chapter?
    var id: String { manga.id }
}

struct HistoryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var searchText = ""
    @State private var activeReaderSession: ReaderSessionContext?
    @State private var showClearConfirm = false

    /// One row per manga (its latest read), like Mihon, so rows have stable unique ids.
    private var rows: [HistoryRowItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seenMangaIds = Set<String>()
        var result: [HistoryRowItem] = []
        let sortedEntries = store.history.sorted { $0.readAt > $1.readAt }
        for entry in sortedEntries {
            guard !seenMangaIds.contains(entry.mangaId),
                  let manga = store.manga(withId: entry.mangaId) else { continue }
            if !query.isEmpty && !manga.title.lowercased().contains(query) { continue }
            seenMangaIds.insert(entry.mangaId)
            let chapter = store.chapters(for: manga.id).first(where: { $0.id == entry.chapterId })
            result.append(HistoryRowItem(entry: entry, manga: manga, chapter: chapter))
        }
        return result
    }

    var body: some View {
        let currentRows = rows
        return NavigationView {
            Group {
                if currentRows.isEmpty {
                    MihonEmptyStateView(
                        kaomoji: "(·_·)",
                        title: "Nothing read recently",
                        subtitle: store.settings.incognitoMode
                            ? "Incognito mode is active, reading history is paused."
                            : "Chapters you read will appear here so you can jump right back in."
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(currentRows) { row in
                                historyRow(row)
                                Divider().padding(.leading, 78)
                            }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search history...")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(store.history.isEmpty)
                }
            }
            .alert(isPresented: $showClearConfirm) {
                Alert(
                    title: Text("Clear all reading history?"),
                    primaryButton: .destructive(Text("Clear")) {
                        store.clearAllHistory()
                    },
                    secondaryButton: .cancel()
                )
            }
            .fullScreenCover(item: $activeReaderSession) { session in
                ReaderView(manga: session.manga, chapter: session.initialChapter)
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func historyRow(_ row: HistoryRowItem) -> some View {
        let resumeChapter = row.chapter ?? store.nextUnreadChapter(for: row.manga.id)
        return HStack(spacing: 12) {
            NavigationLink(destination: MangaDetailView(manga: row.manga)) {
                MihonAsyncImage(
                    urlString: row.manga.thumbnailUrl,
                    headers: store.source(for: row.manga.sourceId)?.imageHeaders() ?? [:]
                )
                .frame(width: 50, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                if let chapter = resumeChapter {
                    activeReaderSession = ReaderSessionContext(manga: row.manga, initialChapter: chapter)
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.manga.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    if let chapter = row.chapter {
                        Text("\(chapter.name) • Page \(row.entry.pageRead + 1)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Text(Self.timeFormatter.string(from: row.entry.readAt))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.removeHistory(forMangaId: row.manga.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
