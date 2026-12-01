import Foundation

public nonisolated enum ClipboardItemKind: String, Codable, Sendable {
    case text
    case image
}

public nonisolated enum ClipboardRetention: String, CaseIterable, Codable, Identifiable, Sendable {
    case sevenDays
    case oneMonth
    case forever

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sevenDays: return "7 天"
        case .oneMonth: return "1 个月"
        case .forever: return "永久"
        }
    }

    public var timeInterval: TimeInterval? {
        switch self {
        case .sevenDays: return 7 * 24 * 60 * 60
        case .oneMonth: return 30 * 24 * 60 * 60
        case .forever: return nil
        }
    }
}

public nonisolated struct ClipboardItem: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let kind: ClipboardItemKind
    public let textContent: String?
    public let imageFileName: String?
    public let thumbnailFileName: String?
    public let imageWidth: Int?
    public let imageHeight: Int?
    public let byteSize: Int
    public let contentHash: String
    public let createdAt: Date

    public var previewLine: String {
        switch kind {
        case .text:
            let raw = textContent ?? ""
            let collapsed = raw
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if collapsed.count > 90 {
                return String(collapsed.prefix(90)) + "…"
            }
            return collapsed.isEmpty ? "(空白文本)" : collapsed
        case .image:
            if let w = imageWidth, let h = imageHeight {
                return "图片 \(w) × \(h)"
            }
            return "图片"
        }
    }

    public var formattedByteSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .file)
    }
}
