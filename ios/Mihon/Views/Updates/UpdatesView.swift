import SwiftUI

struct UpdatesView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var activeReaderSession: ReaderSessionContext?

    private struct DayUpdatesGroup: Identifiable {
        let dayKey: String
        let title: String
        let items: [ChapterUpdateItem]
        var id: String { dayKey }
    }

    private var groupedUpdates: [DayUpdatesGroup] {
        let pairs = store.recentUpdates
        let calendar = Calendar.current
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none

        let keyFormatter = DateFormatter()
        keyFormatter.dateFormat = "yyyy-MM-dd"

        var buckets: [String: (title: String, items: [ChapterUpdateItem])] = [:]
        var orderedKeys: [String] = []

        for pair in pairs {
            let date = pair.chapter.dateUpload ?? pair.chapter.dateFetch
            let key = keyFormatter.string(from: date)
            let label: String
            if calendar.isDateInToday(date) {
                label = "Today"
            } else if calendar.isDateInYesterday(date) {
                label = "Yesterday"
            } else {
                label = df.string(from: date)
            }
            if buckets[key] == nil {
                orderedKeys.append(key)
                buckets[key] = (label, [pair])
            } else {
                buckets[key]?.items.append(pair)
            }
        }

        return orderedKeys.compactMap { key in
            guard let b = buckets[key] else { return nil }
            return DayUpdatesGroup(dayKey: key, title: b.title, items: b.items)
        }
    }

    var body: some View {
        NavigationView {
            Group {
                if groupedUpdates.isEmpty {
                    MihonEmptyStateView(
                        kaomoji: "(·_·)",
                        title: "No recent updates",
                        subtitle: "Add manga to your library and pull to refresh to check for new chapters."
                    )
                } else {
                    List {
                        ForEach(groupedUpdates) { group in
                            Section(header: Text(group.title)) {
                                ForEach(group.items) { item in
                                    updateRow(manga: item.manga, chapter: item.chapter)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable {
                        await store.refreshLibraryUpdates()
                    }
                }
            }
            .navigationTitle("Updates")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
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
            .fullScreenCover(item: $activeReaderSession) { session in
                ReaderView(manga: session.manga, chapter: session.initialChapter)
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(.stack)
    }

    private func updateRow(manga: Manga, chapter: Chapter) -> some View {
        HStack(spacing: 12) {
            NavigationLink(destination: MangaDetailView(manga: manga)) {
                MihonAsyncImage(
                    urlString: manga.thumbnailUrl,
                    headers: store.source(for: manga.sourceId)?.imageHeaders() ?? [:]
                )
                .frame(width: 44, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .frame(width: 44, height: 62)

            Button {
                activeReaderSession = ReaderSessionContext(manga: manga, initialChapter: chapter)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(manga.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(chapter.read ? .secondary : .primary)
                        .lineLimit(1)
                    Text(chapter.name)
                        .font(.caption)
                        .foregroundColor(chapter.read ? .secondary.opacity(0.8) : .secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if store.isChapterDownloaded(chapter) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            } else if store.downloads[chapter.id]?.state == .downloading {
                ProgressView()
                    .scaleEffect(0.8)
            } else if manga.sourceId != "local" {
                Button {
                    store.downloadChapter(chapter, manga: manga)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}
