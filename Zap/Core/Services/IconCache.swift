import AppKit
import Foundation

public final class IconCache {
    public static let shared = IconCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        return c
    }()

    private init() {}

    public func icon(forAppPath path: String, size: CGFloat = 32) -> NSImage {
        let key = "\(path)@\(Int(size))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let rawIcon = NSWorkspace.shared.icon(forFile: path)
        let targetSize = NSSize(width: size, height: size)
        let scaled = NSImage(size: targetSize)
        scaled.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        rawIcon.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: rawIcon.size),
            operation: .copy,
            fraction: 1.0
        )
        scaled.unlockFocus()
        cache.setObject(scaled, forKey: key)
        return scaled
    }

    public func clear() {
        cache.removeAllObjects()
    }
}
