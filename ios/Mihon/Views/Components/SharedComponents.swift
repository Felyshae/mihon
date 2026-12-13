import SwiftUI
import UIKit
import SafariServices

struct MihonEmptyStateView: View {
    let kaomoji: String
    let title: String
    let subtitle: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    static let kaomojis = ["(･o･;)", "Σ(ಠ_ಠ)", "(˘･_･˘)", "(>_<)", "(·_·)", "ಥ_ಥ"]

    init(
        kaomoji: String? = nil,
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.kaomoji = kaomoji ?? (Self.kaomojis.first ?? "(･o･;)")
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(kaomoji)
                .font(.system(size: 42, weight: .medium, design: .rounded))
                .foregroundColor(.secondary.opacity(0.75))
                .padding(.bottom, 4)

            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct MangaCoverCard: View {
    let manga: Manga
    var headers: [String: String] = [:]
    var displayMode: LibraryDisplayMode = .comfortableGrid
    var unreadCount: Int = 0
    var downloadedCount: Int = 0
    var showInLibraryBadge: Bool = false

    var body: some View {
        switch displayMode {
        case .list:
            HStack(spacing: 12) {
                MihonAsyncImage(urlString: manga.thumbnailUrl, headers: headers)
                    .frame(width: 52, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(manga.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    if let author = manga.author, !author.isEmpty {
                        Text(author)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                badgesView
            }
            .padding(.vertical, 4)

        case .compactGrid:
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay(
                        MihonAsyncImage(urlString: manga.thumbnailUrl, headers: headers)
                    )
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                Text(manga.title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(7)
            }
            .overlay(alignment: .topLeading) {
                badgesOverlay
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .comfortableGrid:
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .overlay(
                        MihonAsyncImage(urlString: manga.thumbnailUrl, headers: headers)
                    )
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        badgesOverlay
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(manga.title)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 32, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder
    private var badgesOverlay: some View {
        HStack(spacing: 3) {
            if showInLibraryBadge && manga.inLibrary {
                Text("In library")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                badgesView
            }
        }
        .padding(5)
    }

    @ViewBuilder
    private var badgesView: some View {
        HStack(spacing: 3) {
            if downloadedCount > 0 {
                Text("\(downloadedCount)")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.green)
                    .foregroundColor(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            if unreadCount > 0 {
                Text("\(unreadCount)")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct SafariWebSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
