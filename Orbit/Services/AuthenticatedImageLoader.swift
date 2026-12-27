import Foundation
import SwiftUI
import UIKit

@MainActor
final class AuthenticatedImageLoader {
    static let shared = AuthenticatedImageLoader()

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let cacheDir: URL

    private init() {
        memoryCache.countLimit = 120
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheDir = base.appendingPathComponent("OrbitUploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func cacheKey(baseURL: String, uploadId: String) -> String {
        let safeBase = baseURL.replacingOccurrences(of: "[^a-zA-Z0-9]", with: "_", options: .regularExpression)
        let safeId = uploadId.replacingOccurrences(of: "[^a-zA-Z0-9_-]", with: "_", options: .regularExpression)
        return "\(safeBase)__\(safeId)"
    }

    func cachedImage(baseURL: String, uploadId: String) -> UIImage? {
        let key = cacheKey(baseURL: baseURL, uploadId: uploadId)
        if let mem = memoryCache.object(forKey: key as NSString) {
            return mem
        }
        let diskURL = cacheDir.appendingPathComponent(key)
        if let data = try? Data(contentsOf: diskURL), let img = UIImage(data: data) {
            memoryCache.setObject(img, forKey: key as NSString)
            return img
        }
        return nil
    }

    func storeLocalImage(_ image: UIImage, data: Data, baseURL: String, uploadId: String) {
        let key = cacheKey(baseURL: baseURL, uploadId: uploadId)
        memoryCache.setObject(image, forKey: key as NSString)
        try? data.write(to: cacheDir.appendingPathComponent(key), options: [.atomic])
    }

    func loadImage(baseURL: String, token: String, uploadId: String) async -> UIImage? {
        if let existing = cachedImage(baseURL: baseURL, uploadId: uploadId) {
            return existing
        }
        let key = cacheKey(baseURL: baseURL, uploadId: uploadId)
        if let task = inFlight[key] {
            return await task.value
        }

        let normalized = HubClient.normalizeBaseURL(baseURL)
        let encoded = uploadId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? uploadId
        guard let url = URL(string: "\(normalized)/api/uploads/\(encoded)") else { return nil }
        let diskURL = cacheDir.appendingPathComponent(key)

        let task = Task<UIImage?, Never> {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let image = UIImage(data: data) else {
                    return nil
                }
                try? data.write(to: diskURL, options: [.atomic])
                return image
            } catch {
                return nil
            }
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        if let result {
            memoryCache.setObject(result, forKey: key as NSString)
        }
        return result
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        try? FileManager.default.removeItem(at: cacheDir)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }
}

struct AuthenticatedImageView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    let attachment: ImageAttachment
    var width: CGFloat = 120
    var height: CGFloat = 120
    var cornerRadius: CGFloat = 14

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else if failed {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(OrbitColors.surfaceElevated(scheme))
                    .frame(width: width, height: height)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 20))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    )
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(OrbitColors.surfaceElevated(scheme))
                    .frame(width: width, height: height)
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(OrbitColors.border(scheme), lineWidth: 0.6)
        )
        .task(id: attachment.id) {
            if let cached = AuthenticatedImageLoader.shared.cachedImage(baseURL: store.hubURL, uploadId: attachment.id) {
                image = cached
                return
            }
            guard let token = store.hubToken, !token.isEmpty, !store.hubURL.isEmpty else {
                failed = true
                return
            }
            let loaded = await AuthenticatedImageLoader.shared.loadImage(
                baseURL: store.hubURL,
                token: token,
                uploadId: attachment.id
            )
            if let loaded {
                image = loaded
            } else {
                failed = true
            }
        }
    }
}
