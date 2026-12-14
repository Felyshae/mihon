import SwiftUI
import UIKit
import ImageIO

final class ImageCacheManager {
    static let shared = ImageCacheManager()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let cacheDirectory: URL

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = base.appendingPathComponent("MihonImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDirectory = dir
        self.memoryCache.countLimit = 45
        self.memoryCache.totalCostLimit = 60 * 1024 * 1024 // 60 MB cap for 2 GB RAM devices (iPad Mini 4)
    }

    private func storeInMemory(_ img: UIImage, for key: NSString) {
        let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
        memoryCache.setObject(img, forKey: key, cost: max(1, cost))
    }

    func memoryKey(
        urlString: String?,
        localFileUrl: URL? = nil,
        archivePath: String? = nil,
        archiveEntryName: String? = nil,
        isReaderPage: Bool = false
    ) -> NSString? {
        let suffix = isReaderPage ? ":p" : ":t"
        if let local = localFileUrl {
            return "file:\(local.path)\(suffix)" as NSString
        }
        if let archPath = archivePath, let entry = archiveEntryName {
            return "zip:\(archPath)::\(entry)\(suffix)" as NSString
        }
        if let raw = urlString, !raw.isEmpty {
            return "\(Self.fnv1aHex(raw))\(suffix)" as NSString
        }
        return nil
    }

    func cachedImage(
        urlString: String?,
        localFileUrl: URL? = nil,
        archivePath: String? = nil,
        archiveEntryName: String? = nil,
        isReaderPage: Bool = false
    ) -> UIImage? {
        guard let key = memoryKey(
            urlString: urlString,
            localFileUrl: localFileUrl,
            archivePath: archivePath,
            archiveEntryName: archiveEntryName,
            isReaderPage: isReaderPage
        ) else { return nil }
        return memoryCache.object(forKey: key)
    }

    func image(
        urlString: String?,
        localFileUrl: URL? = nil,
        archivePath: String? = nil,
        archiveEntryName: String? = nil,
        headers: [String: String] = [:],
        isReaderPage: Bool = false
    ) async -> UIImage? {
        if let local = localFileUrl,
           let key = memoryKey(urlString: nil, localFileUrl: local, isReaderPage: isReaderPage) {
            if let mem = memoryCache.object(forKey: key) { return mem }
            let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                guard FileManager.default.fileExists(atPath: local.path),
                      let data = try? Data(contentsOf: local) else { return nil }
                return Self.decodeImage(from: data, isReaderPage: isReaderPage)
            }.value
            if let img = loaded {
                storeInMemory(img, for: key)
            }
            return loaded
        }

        if let archPath = archivePath, let entry = archiveEntryName,
           let key = memoryKey(urlString: nil, archivePath: archPath, archiveEntryName: entry, isReaderPage: isReaderPage) {
            if let mem = memoryCache.object(forKey: key) { return mem }
            let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                let fileURL = URL(fileURLWithPath: archPath)
                guard let data = ZipArchiveReader.extractEntryData(at: fileURL, entryName: entry) else {
                    return nil
                }
                return Self.decodeImage(from: data, isReaderPage: isReaderPage)
            }.value
            if let img = loaded {
                storeInMemory(img, for: key)
            }
            return loaded
        }

        guard let raw = urlString, !raw.isEmpty else { return nil }
        if raw.hasPrefix("file://"), let fUrl = URL(string: raw) {
            return await Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: fUrl) else { return nil }
                return Self.decodeImage(from: data, isReaderPage: isReaderPage)
            }.value
        }

        let cacheKey = Self.fnv1aHex(raw)
        let nsKey = (cacheKey + (isReaderPage ? ":p" : ":t")) as NSString
        if let mem = memoryCache.object(forKey: nsKey) {
            return mem
        }

        let diskUrl = cacheDirectory.appendingPathComponent(cacheKey)
        let diskLoaded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: diskUrl.path),
                  let data = try? Data(contentsOf: diskUrl) else { return nil }
            return Self.decodeImage(from: data, isReaderPage: isReaderPage)
        }.value
        if let img = diskLoaded {
            storeInMemory(img, for: nsKey)
            return img
        }

        guard let url = URL(string: raw) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30)
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let img = Self.decodeImage(from: data, isReaderPage: isReaderPage) else { return nil }
                try? data.write(to: diskUrl, options: .atomic)
                return img
            }.value
            if let img = decoded {
                storeInMemory(img, for: nsKey)
            }
            return decoded
        } catch {
            return nil
        }
    }

    /// Forces JPEG/PNG/WebP decompression off the main thread and downsamples oversized
    /// images so scrolling stays smooth without hitting the 2 GB RAM ceiling on iPad Mini 4.
    private static func decodeImage(from data: Data, isReaderPage: Bool) -> UIImage? {
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let pixelW = (props?[kCGImagePropertyPixelWidth] as? CGFloat) ?? 0
            let pixelH = (props?[kCGImagePropertyPixelHeight] as? CGFloat) ?? 0

            let maxDimension: CGFloat
            if isReaderPage {
                // Keep tall webtoon strips crisp along their width while capping memory
                if pixelW > 0 && pixelH > pixelW * 2.5 {
                    let targetW = min(pixelW, 1200)
                    let scale = targetW / pixelW
                    maxDimension = min(4096, max(1600, pixelH * scale))
                } else {
                    maxDimension = 1800
                }
            } else {
                maxDimension = 520
            }

            let maxSide = max(pixelW, pixelH)
            if maxSide > maxDimension {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension)
                ]
                if let cgImg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                    return UIImage(cgImage: cgImg)
                }
            }
        }

        guard let rawImg = UIImage(data: data) else { return nil }
        return rawImg.preparingForDisplay() ?? rawImg
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        let dir = cacheDirectory
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func diskCacheSizeString() -> String {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return "0.0 MB"
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        let mb = Double(total) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    private static func fnv1aHex(_ input: String) -> String {
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        for byte in input.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 0x100000001b3
            h2 &*= 0x100000001b3
            h2 ^= UInt64(byte)
        }
        return String(format: "%016llx%016llx", h1, h2)
    }
}

struct MihonAsyncImage: View {
    let urlString: String?
    var headers: [String: String] = [:]
    var contentMode: ContentMode = .fill

    @State private var loadedImage: UIImage?
    @State private var isLoading = false

    var body: some View {
        ZStack {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.18))
                    .overlay(
                        Group {
                            if isLoading {
                                ProgressView()
                            } else {
                                Image(systemName: "book.closed")
                                    .font(.system(size: 22))
                                    .foregroundColor(.secondary.opacity(0.6))
                            }
                        }
                    )
            }
        }
        .task(id: urlString ?? "") {
            guard let urlString = urlString, !urlString.isEmpty else {
                loadedImage = nil
                return
            }
            if let cached = ImageCacheManager.shared.cachedImage(urlString: urlString, isReaderPage: false) {
                loadedImage = cached
                isLoading = false
                return
            }
            isLoading = true
            let img = await ImageCacheManager.shared.image(
                urlString: urlString,
                headers: headers,
                isReaderPage: false
            )
            await MainActor.run {
                loadedImage = img
                isLoading = false
            }
        }
    }
}
