import SwiftUI
import UIKit
import CryptoKit

actor ImageCacheManager {
    static let shared = ImageCacheManager()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let cacheDirectory: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("MihonImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDirectory = dir
        self.memoryCache.countLimit = 180
    }

    func image(
        urlString: String?,
        localFileUrl: URL? = nil,
        archivePath: String? = nil,
        archiveEntryName: String? = nil,
        headers: [String: String] = [:]
    ) async -> UIImage? {
        if let local = localFileUrl, FileManager.default.fileExists(atPath: local.path) {
            let key = "file:\(local.path)" as NSString
            if let mem = memoryCache.object(forKey: key) { return mem }
            if let data = try? Data(contentsOf: local), let img = UIImage(data: data) {
                memoryCache.setObject(img, forKey: key)
                return img
            }
        }

        if let archPath = archivePath, let entry = archiveEntryName {
            let key = "zip:\(archPath)::\(entry)" as NSString
            if let mem = memoryCache.object(forKey: key) { return mem }
            let fileURL = URL(fileURLWithPath: archPath)
            if let data = ZipArchiveReader.extractEntryData(at: fileURL, entryName: entry),
               let img = UIImage(data: data) {
                memoryCache.setObject(img, forKey: key)
                return img
            }
        }

        guard let raw = urlString, !raw.isEmpty else { return nil }
        if raw.hasPrefix("file://"), let fUrl = URL(string: raw) {
            if let data = try? Data(contentsOf: fUrl), let img = UIImage(data: data) {
                return img
            }
        }

        let cacheKey = sha256Hex(raw)
        let nsKey = cacheKey as NSString
        if let mem = memoryCache.object(forKey: nsKey) {
            return mem
        }

        let diskUrl = cacheDirectory.appendingPathComponent(cacheKey)
        if FileManager.default.fileExists(atPath: diskUrl.path),
           let data = try? Data(contentsOf: diskUrl),
           let img = UIImage(data: data) {
            memoryCache.setObject(img, forKey: nsKey)
            return img
        }

        guard let url = URL(string: raw) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30)
        req.setValue("Mihon-iOS/0.19.0", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            guard let img = UIImage(data: data) else { return nil }
            memoryCache.setObject(img, forKey: nsKey)
            try? data.write(to: diskUrl, options: .atomic)
            return img
        } catch {
            return nil
        }
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func diskCacheSizeString() -> String {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return "0 MB"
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

    private func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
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
        .task(id: urlString) {
            guard let urlString = urlString, !urlString.isEmpty else {
                loadedImage = nil
                return
            }
            isLoading = true
            loadedImage = await ImageCacheManager.shared.image(urlString: urlString, headers: headers)
            isLoading = false
        }
    }
}
