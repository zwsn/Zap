import AppKit
import Foundation

public final class IconCache {
    public static let shared = IconCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 160
        c.totalCostLimit = 8 * 1024 * 1024 // 8 MB
        return c
    }()

    private init() {}

    public func icon(forAppPath path: String, size: CGFloat = 32) -> NSImage {
        let pixelSize = max(16, Int(ceil(size)))
        let key = "\(path)@\(pixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let rawIcon = NSWorkspace.shared.icon(forFile: path)
        let targetSize = NSSize(width: CGFloat(pixelSize), height: CGFloat(pixelSize))
        let rendered = NSImage(size: targetSize, flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            rawIcon.draw(
                in: rect,
                from: NSRect(origin: .zero, size: rawIcon.size),
                operation: .copy,
                fraction: 1.0
            )
            return true
        }
        // Approximate 2x Retina RGBA cost
        let estimatedCost = pixelSize * pixelSize * 16
        cache.setObject(rendered, forKey: key, cost: estimatedCost)
        return rendered
    }

    public func clear() {
        cache.removeAllObjects()
    }
}
