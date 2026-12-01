import AppKit
import Foundation

public final class ClipboardImageCache {
    public static let shared = ClipboardImageCache()

    private let thumbCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 80
        return c
    }()

    private let previewCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 12
        return c
    }()

    private init() {}

    public func thumbnail(for item: ClipboardItem) -> NSImage? {
        guard item.kind == .image else { return nil }
        let fileName = item.thumbnailFileName ?? item.imageFileName
        guard let fileName else { return nil }
        let key = fileName as NSString
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        let url = ClipboardStore.shared.imageURL(for: fileName)
        guard let image = NSImage(contentsOf: url) else { return nil }
        thumbCache.setObject(image, forKey: key)
        return image
    }

    public func fullImage(for item: ClipboardItem) -> NSImage? {
        guard item.kind == .image, let fileName = item.imageFileName else { return nil }
        let key = fileName as NSString
        if let cached = previewCache.object(forKey: key) {
            return cached
        }
        let url = ClipboardStore.shared.imageURL(for: fileName)
        guard let image = NSImage(contentsOf: url) else { return nil }
        previewCache.setObject(image, forKey: key)
        return image
    }

    public func clear() {
        thumbCache.removeAllObjects()
        previewCache.removeAllObjects()
    }
}
