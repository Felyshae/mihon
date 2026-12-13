import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var selectedTab: Int = 0

    private var effectiveDark: Bool {
        switch store.settings.appearanceMode {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var palette: MihonPalette {
        store.settings.themePreset.palette(
            isDark: effectiveDark,
            pureBlack: store.settings.pureBlackDark
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.settings.incognitoMode {
                HStack(spacing: 6) {
                    Image(systemName: "eyeglasses")
                    Text("Incognito mode")
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color.purple)
                .foregroundColor(.white)
            }

            if store.settings.downloadedOnlyMode {
                HStack(spacing: 6) {
                    Image(systemName: "icloud.slash")
                    Text("Downloaded only")
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color.orange)
                .foregroundColor(.black)
            }

            if let banner = store.statusBannerMessage {
                HStack {
                    Text(banner)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.statusBannerMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.primary)
                .foregroundColor(palette.onPrimary)
            }

            TabView(selection: $selectedTab) {
                LibraryView(onJumpToBrowse: { selectedTab = 3 })
                    .tabItem {
                        Label("Library", systemImage: "books.vertical")
                    }
                    .tag(0)

                UpdatesView()
                    .tabItem {
                        Label("Updates", systemImage: "exclamationmark.bubble")
                    }
                    .tag(1)

                HistoryView()
                    .tabItem {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                    .tag(2)

                BrowseView()
                    .tabItem {
                        Label("Browse", systemImage: "safari")
                    }
                    .tag(3)

                MoreView()
                    .tabItem {
                        Label("More", systemImage: "ellipsis")
                    }
                    .tag(4)
            }
            .accentColor(palette.primary)
        }
        .preferredColorScheme(store.settings.appearanceMode.colorScheme)
    }
}
