import UIKit
import AVFoundation

final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, UIImage>()
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    func cached(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func thumbnail(for url: URL, key: String) async -> UIImage? {
        if let cached = cached(for: key) { return cached }
        if let running = tasks[key] { return await running.value }

        let isPhoto = MediaLibrary.photoExtensions.contains(url.pathExtension.lowercased())
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            if isPhoto {
                return Self.downscaledImage(at: url, maxSide: 600)
            }
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            let time = CMTime(seconds: 1.0, preferredTimescale: 600)
            if let cgImage = (try? await generator.image(at: time))?.image {
                return UIImage(cgImage: cgImage)
            }
            if let cgImage = (try? await generator.image(at: .zero))?.image {
                return UIImage(cgImage: cgImage)
            }
            return nil
        }
        tasks[key] = task
        let image = await task.value
        tasks[key] = nil
        if let image { cache.setObject(image, forKey: key as NSString) }
        return image
    }

    private static func downscaledImage(at url: URL, maxSide: CGFloat) -> UIImage? {
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
