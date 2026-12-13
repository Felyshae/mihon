import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @EnvironmentObject private var store: LibraryStore

    @State private var showFileImporter = false
    @State private var exportedBackupURL: URL?
    @State private var showBackupShareSheet = false
    @State private var cacheSizeLabel = "0.0 MB"

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.15))
                                .frame(width: 56, height: 56)
                            Text("み")
                                .font(.system(size: 30, weight: .black, design: .rounded))
                                .foregroundColor(.accentColor)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mihon iOS")
                                .font(.title3.weight(.bold))
                            Text("v0.19.0 • TrollStore Native Port")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Toggle(isOn: $store.settings.downloadedOnlyMode) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Downloaded only")
                                Text("Filters all entries in your library")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "icloud.slash")
                                .foregroundColor(.accentColor)
                        }
                    }

                    Toggle(isOn: $store.settings.incognitoMode) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Incognito mode")
                                Text("Pauses reading history")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "eyeglasses")
                                .foregroundColor(.purple)
                        }
                    }
                }

                Section {
                    NavigationLink(destination: DownloadQueueView()) {
                        HStack {
                            Label("Download queue", systemImage: "arrow.down.circle")
                            Spacer()
                            let activeCount = store.downloads.values.filter { $0.state == .downloading }.count
                            if activeCount > 0 {
                                Text("\(activeCount) active")
                                    .font(.caption)
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }

                    NavigationLink(destination: CategoriesEditorView()) {
                        Label("Categories", systemImage: "folder")
                    }

                    NavigationLink(destination: StatisticsView()) {
                        Label("Statistics", systemImage: "chart.bar")
                    }
                }

                Section(header: Text("Data & Storage")) {
                    Button {
                        if let url = store.createBackupFileURL() {
                            exportedBackupURL = url
                            showBackupShareSheet = true
                        }
                    } label: {
                        Label("Create backup (.tachibk)", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Restore backup (.tachibk)", systemImage: "arrow.counterclockwise.icloud")
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Import local CBZ / ZIP comic", systemImage: "doc.zipper")
                    }

                    Button(role: .destructive) {
                        Task {
                            await ImageCacheManager.shared.clearCache()
                            cacheSizeLabel = await ImageCacheManager.shared.diskCacheSizeString()
                        }
                    } label: {
                        HStack {
                            Label("Clear image cache", systemImage: "trash")
                            Spacer()
                            Text(cacheSizeLabel)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text("Settings")) {
                    NavigationLink(destination: AppearanceSettingsView()) {
                        Label("Appearance & Themes", systemImage: "paintpalette")
                    }

                    NavigationLink(destination: ReaderDefaultsSettingsView()) {
                        Label("Reader", systemImage: "book")
                    }

                    NavigationLink(destination: SecuritySettingsView()) {
                        Label("Security (Face ID / Passcode)", systemImage: "lock.shield")
                    }

                    NavigationLink(destination: AboutMihonView()) {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("More")
            .task {
                cacheSizeLabel = await ImageCacheManager.shared.diskCacheSizeString()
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
            .sheet(isPresented: $showBackupShareSheet) {
                if let url = exportedBackupURL {
                    ActivityShareSheet(items: [url])
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Subscreens

struct DownloadQueueView: View {
    @EnvironmentObject private var store: LibraryStore

    private var sortedTasks: [DownloadTaskItem] {
        store.downloads.values.sorted { $0.chapterName < $1.chapterName }
    }

    var body: some View {
        Group {
            if sortedTasks.isEmpty {
                MihonEmptyStateView(
                    kaomoji: "(·_·)",
                    title: "No active downloads",
                    subtitle: "Tap the download icon next to any chapter to save it for offline reading."
                )
            } else {
                List {
                    ForEach(sortedTasks) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.mangaTitle)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(item.state.rawValue.capitalized)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(item.state == .failed ? .red : .accentColor)
                            }
                            Text(item.chapterName)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            ProgressView(value: item.progress)
                            Text("\(item.downloadedPages) / \(item.totalPages) pages")
                                .font(.caption2)
                                .foregroundColor(.secondary)

                            if let err = item.errorMessage {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundColor(.red)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("Download Queue")
        .toolbar {
            if !sortedTasks.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear Finished") {
                        store.downloads = store.downloads.filter { $0.value.state == .downloading }
                    }
                }
            }
        }
    }
}

struct CategoriesEditorView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var newCategoryName = ""

    var body: some View {
        List {
            Section(header: Text("New Category")) {
                HStack {
                    TextField("Category name (e.g. Action, Reading)", text: $newCategoryName)
                    Button("Add") {
                        store.addCategory(name: newCategoryName)
                        newCategoryName = ""
                    }
                    .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section(header: Text("Existing Categories")) {
                if store.categories.isEmpty {
                    Text("No custom categories yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(store.categories) { cat in
                        Text(cat.name)
                            .swipeActions {
                                Button(role: .destructive) {
                                    store.deleteCategory(cat)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle("Categories")
    }
}

struct StatisticsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        let lib = store.libraryMangas
        let allLibraryChapters = lib.flatMap { store.chapters(for: $0.id) }
        let readChapters = allLibraryChapters.filter(\.read).count
        let downloadedChapters = allLibraryChapters.filter { store.isChapterDownloaded($0) }.count
        let completedManga = lib.filter { $0.status == .completed || $0.status == .publishingFinished }.count

        List {
            Section(header: Text("Overview")) {
                statRow("Manga in library", value: "\(lib.count)")
                statRow("Completed manga", value: "\(completedManga)")
                statRow("Total chapters", value: "\(allLibraryChapters.count)")
                statRow("Read chapters", value: "\(readChapters)")
                statRow("Downloaded chapters", value: "\(downloadedChapters)")
                statRow("History entries", value: "\(store.history.count)")
            }
        }
        .navigationTitle("Statistics")
    }

    private func statRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .font(.headline)
                .foregroundColor(.accentColor)
        }
    }
}

struct AppearanceSettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section(header: Text("Dark Mode")) {
                Picker("Appearance", selection: $store.settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Pure black dark mode (AMOLED)", isOn: $store.settings.pureBlackDark)
            }

            Section(header: Text("Mihon App Theme")) {
                ForEach(MihonThemePreset.allCases) { preset in
                    let preview = preset.palette(isDark: true, pureBlack: false)
                    Button {
                        store.settings.themePreset = preset
                    } label: {
                        HStack(spacing: 12) {
                            HStack(spacing: 4) {
                                Circle().fill(preview.primary).frame(width: 18, height: 18)
                                Circle().fill(preview.tertiary).frame(width: 18, height: 18)
                                Circle().fill(preview.background).frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Color.gray.opacity(0.4), lineWidth: 1))
                            }
                            Text(preset.rawValue)
                                .foregroundColor(.primary)
                            Spacer()
                            if store.settings.themePreset == preset {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(preview.primary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Appearance")
    }
}

struct ReaderDefaultsSettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section(header: Text("Default Reading Mode")) {
                Picker("Reading Mode", selection: $store.settings.defaultReaderMode) {
                    ForEach(ReaderMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
            }

            Section(header: Text("Display & Controls")) {
                Toggle("Show page number", isOn: $store.settings.showPageNumber)
                Toggle("Tap zones to turn page", isOn: $store.settings.tapZonesEnabled)
                Toggle("Keep screen awake while reading", isOn: $store.settings.keepScreenOn)
                Toggle("Black reader background", isOn: $store.settings.readerBackgroundBlack)
            }
        }
        .navigationTitle("Reader Settings")
    }
}

struct SecuritySettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section(
                header: Text("App Lock"),
                footer: Text("When enabled, Mihon requires Face ID, Touch ID, or device passcode on launch.")
            ) {
                Toggle("Require biometric unlock", isOn: $store.settings.biometricLockEnabled)
            }
        }
        .navigationTitle("Security")
    }
}

struct AboutMihonView: View {
    var body: some View {
        List {
            Section {
                LabeledRow(label: "App", value: "Mihon for iOS")
                LabeledRow(label: "Version", value: "0.19.0 (Unsigned TrollStore IPA)")
                LabeledRow(label: "Bundle ID", value: "app.mihon.ios")
                LabeledRow(label: "Backup Format", value: ".tachibk (Protobuf + GZIP)")
                LabeledRow(label: "Local Comics", value: "Files > On My iPhone > Mihon > Local")
            }

            Section(header: Text("Links")) {
                if let url = URL(string: "https://mihon.app") {
                    Link("Mihon Website (mihon.app)", destination: url)
                }
                if let repo = URL(string: "https://github.com/Felyshae/mihon") {
                    Link("GitHub Fork (Felyshae/mihon)", destination: repo)
                }
            }
        }
        .navigationTitle("About")
    }
}

private struct LabeledRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}
