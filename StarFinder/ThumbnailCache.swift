import Foundation
import ImageIO

/// Thumbnails for the grid: a few at a time, cancelled when a cell scrolls away.
nonisolated final class ThumbnailCache: @unchecked Sendable {
    static let shared: ThumbnailCache = ThumbnailCache()

    private let cache : NSCache<NSString, CGImage> = NSCache<NSString, CGImage>()
    private let queue : OperationQueue             = OperationQueue()

    private final class CancelFlag: @unchecked Sendable {
        private let lock  : NSLock = NSLock()
        private var value : Bool   = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func cancel() { lock.lock(); value = true; lock.unlock() }
    }

    init() {
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService            = .userInitiated
        cache.totalCostLimit              = 400 * 1024 * 1024
    }

    func image(for url: URL, maxPixel: Int) async -> CGImage? {
        let key: String = url.path + "|" + String(maxPixel)
        if let hit: CGImage = cache.object(forKey: key as NSString) { return hit }
        let flag: CancelFlag = CancelFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<CGImage?, Never>) in
                queue.addOperation {
                    if flag.isCancelled { continuation.resume(returning: nil); return }
                    let image: CGImage? = ThumbnailCache.thumbnail(url: url, maxPixel: maxPixel)
                    if let found: CGImage = image {
                        self.cache.setObject(found, forKey: key as NSString, cost: found.bytesPerRow * found.height)
                    }
                    continuation.resume(returning: image)
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// Uses the preview inside the file when it is big enough (fast), otherwise creates one from the image.
    private static func thumbnail(url: URL, maxPixel: Int) -> CGImage? {
        let sourceOptions: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source: CGImageSource = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent : true,
            kCGImageSourceCreateThumbnailWithTransform     : true,
            kCGImageSourceShouldCacheImmediately           : true,
            kCGImageSourceThumbnailMaxPixelSize            : maxPixel
        ]
        if let image: CGImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
           Double(max(image.width, image.height)) >= Double(maxPixel) * 0.7 {
            return image
        }
        options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = nil
        options[kCGImageSourceCreateThumbnailFromImageAlways]   = true
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
