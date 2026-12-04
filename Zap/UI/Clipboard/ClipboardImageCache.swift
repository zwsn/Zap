import AppKit
import Foundation
import ImageIO

public final class ClipboardImageCache {
    public static let shared = ClipboardImageCache()

    private let thumbCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        c.totalCostLimit = 16 * 1024 * 1024 // 16 MB
        return c
    }()

    private let previewCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 16
        c.totalCostLimit = 64 * 1024 * 1024 // 64 MB
        return c
    }()

    private init() {}

    // MARK: - Fast Memory-Only Lookups (Safe for SwiftUI body)

    public func cachedThumbnail(for item: ClipboardItem) -> NSImage? {
        guard item.kind == .image, let fileName = item.thumbnailFileName ?? item.imageFileName else { return nil }
        return thumbCache.object(forKey: fileName as NSString)
    }

    public func cachedFullImage(for item: ClipboardItem) -> NSImage? {
        guard item.kind == .image, let fileName = item.imageFileName else { return nil }
        return previewCache.object(forKey: fileName as NSString)
    }

    // MARK: - Async Off-Main Decoding

    public func loadThumbnail(for item: ClipboardItem) async -> NSImage? {
        guard item.kind == .image, let fileName = item.thumbnailFileName ?? item.imageFileName else { return nil }
        let key = fileName as NSString
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }

        let url = ClipboardStore.shared.imageURL(for: fileName)
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodeDownsampledCGImage(at: url, maxPixelSize: 120)
        }.value

        guard let cgImage = decoded else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let cost = cgImage.bytesPerRow * cgImage.height
        thumbCache.setObject(image, forKey: key, cost: cost)
        return image
    }

    public func loadFullImage(for item: ClipboardItem, maxPixelSize: Int = 1400) async -> NSImage? {
        guard item.kind == .image, let fileName = item.imageFileName else { return nil }
        let key = fileName as NSString
        if let cached = previewCache.object(forKey: key) {
            return cached
        }

        let url = ClipboardStore.shared.imageURL(for: fileName)
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodeDownsampledCGImage(at: url, maxPixelSize: maxPixelSize)
        }.value

        guard let cgImage = decoded else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let cost = cgImage.bytesPerRow * cgImage.height
        previewCache.setObject(image, forKey: key, cost: cost)
        return image
    }

    public func clearPreviewOnly() {
        previewCache.removeAllObjects()
    }

    public func clear() {
        thumbCache.removeAllObjects()
        previewCache.removeAllObjects()
    }

    private nonisolated static func decodeDownsampledCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
            return thumb
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
