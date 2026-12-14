import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedTab: Int = 0

    private struct TabItemSpec: Identifiable {
        let id: Int
        let title: String
        let icon: String
    }

    private let tabs: [TabItemSpec] = [
        TabItemSpec(id: 0, title: "Library", icon: "books.vertical"),
        TabItemSpec(id: 1, title: "Updates", icon: "exclamationmark.bubble"),
        TabItemSpec(id: 2, title: "History", icon: "clock.arrow.circlepath"),
        TabItemSpec(id: 3, title: "Browse", icon: "safari"),
        TabItemSpec(id: 4, title: "More", icon: "ellipsis")
    ]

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

            if sizeClass == .regular {
                // Tablet / iPad Navigation Rail (just like Mihon Tablet UI)
                HStack(spacing: 0) {
                    VStack(spacing: 18) {
                        ForEach(tabs) { tab in
                            Button {
                                selectedTab = tab.id
                            } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: tab.icon)
                                        .font(.title3)
                                    Text(tab.title)
                                        .font(.caption2.weight(selectedTab == tab.id ? .semibold : .regular))
                                }
                                .foregroundColor(selectedTab == tab.id ? palette.primary : .secondary)
                                .frame(width: 72, height: 54)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(selectedTab == tab.id ? palette.primary.opacity(0.14) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.top, 20)
                    .frame(width: 80)
                    .background(Color(UIColor.secondarySystemBackground))

                    Divider()

                    Group {
                        switch selectedTab {
                        case 0: LibraryView(onJumpToBrowse: { selectedTab = 3 })
                        case 1: UpdatesView()
                        case 2: HistoryView()
                        case 3: BrowseView()
                        default: MoreView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accentColor(palette.primary)
            } else {
                TabView(selection: $selectedTab) {
                    LibraryView(onJumpToBrowse: { selectedTab = 3 })
                        .tabItem { Label("Library", systemImage: "books.vertical") }
                        .tag(0)

                    UpdatesView()
                        .tabItem { Label("Updates", systemImage: "exclamationmark.bubble") }
                        .tag(1)

                    HistoryView()
                        .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                        .tag(2)

                    BrowseView()
                        .tabItem { Label("Browse", systemImage: "safari") }
                        .tag(3)

                    MoreView()
                        .tabItem { Label("More", systemImage: "ellipsis") }
                        .tag(4)
                }
                .accentColor(palette.primary)
            }
        }
        .preferredColorScheme(store.settings.appearanceMode.colorScheme)
    }
}
