import SwiftUI
import UIKit

struct ZoomablePageView: UIViewRepresentable {
    let image: UIImage
    var onSingleTapLocation: ((CGPoint, CGSize) -> Void)?

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.bounces = false
        scrollView.isScrollEnabled = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            uiView.setZoomScale(1.0, animated: false)
            context.coordinator.imageView?.image = image
        }
        context.coordinator.onSingleTapLocation = onSingleTapLocation
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSingleTapLocation: onSingleTapLocation)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        var onSingleTapLocation: ((CGPoint, CGSize) -> Void)?

        init(onSingleTapLocation: ((CGPoint, CGSize) -> Void)?) {
            self.onSingleTapLocation = onSingleTapLocation
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.isScrollEnabled = scrollView.zoomScale > 1.01
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let sv = scrollView else { return }
            if sv.zoomScale > 1.05 {
                sv.setZoomScale(1.0, animated: true)
            } else {
                let point = recognizer.location(in: imageView)
                let size = sv.bounds.size
                let w = size.width / 2.5
                let h = size.height / 2.5
                let rect = CGRect(x: point.x - (w / 2), y: point.y - (h / 2), width: w, height: h)
                sv.zoom(to: rect, animated: true)
            }
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard let sv = scrollView else { return }
            let loc = recognizer.location(in: sv)
            onSingleTapLocation?(loc, sv.bounds.size)
        }
    }
}

struct LoadedReaderPageCell: View {
    let page: ReaderPage
    let isWebtoon: Bool
    var onTapZone: ((CGPoint, CGSize) -> Void)?

    @State private var uiImage: UIImage?
    @State private var isLoading = true
    @State private var retryCount = 0

    init(page: ReaderPage, isWebtoon: Bool, onTapZone: ((CGPoint, CGSize) -> Void)? = nil) {
        self.page = page
        self.isWebtoon = isWebtoon
        self.onTapZone = onTapZone
        let cached = ImageCacheManager.shared.cachedImage(
            urlString: page.imageUrl,
            localFileUrl: page.localFileUrl,
            archivePath: page.archivePath,
            archiveEntryName: page.archiveEntryName,
            isReaderPage: true
        )
        self._uiImage = State(initialValue: cached)
        self._isLoading = State(initialValue: cached == nil)
    }

    var body: some View {
        Group {
            if let img = uiImage {
                if isWebtoon {
                    let ratio = max(img.size.width, 1) / max(img.size.height, 1)
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(ratio, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onTapZone?(CGPoint(x: 0.5, y: 0.5), CGSize(width: 1, height: 1))
                        }
                } else {
                    ZoomablePageView(image: img, onSingleTapLocation: onTapZone)
                }
            } else {
                VStack(spacing: 12) {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        Text("Page \(page.index + 1)")
                            .font(.caption)
                            .foregroundColor(.gray)
                    } else {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundColor(.orange)
                        Text("Failed to load page \(page.index + 1)")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Button("Retry") {
                            retryCount += 1
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.15))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: isWebtoon ? 380 : nil, maxHeight: isWebtoon ? nil : .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    onTapZone?(CGPoint(x: 0.5, y: 0.5), CGSize(width: 1, height: 1))
                }
            }
        }
        .task(id: "\(page.id)-\(retryCount)") {
            if uiImage != nil && retryCount == 0 {
                isLoading = false
                return
            }
            isLoading = true
            let loaded = await ImageCacheManager.shared.image(
                urlString: page.imageUrl,
                localFileUrl: page.localFileUrl,
                archivePath: page.archivePath,
                archiveEntryName: page.archiveEntryName,
                headers: page.headers,
                isReaderPage: true
            )
            await MainActor.run {
                uiImage = loaded
                isLoading = false
            }
        }
    }
}
