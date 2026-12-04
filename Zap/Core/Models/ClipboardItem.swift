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

    /// Precomputed display metadata so SwiftUI body never rescans large text blobs.
    public let previewLine: String
    public let characterCount: Int
    public let lineCount: Int
    public let formattedByteSize: String

    public init(
        id: Int64,
        kind: ClipboardItemKind,
        textContent: String?,
        imageFileName: String?,
        thumbnailFileName: String?,
        imageWidth: Int?,
        imageHeight: Int?,
        byteSize: Int,
        contentHash: String,
        createdAt: Date
    ) {
        self.id = id
        self.kind = kind
        self.textContent = textContent
        self.imageFileName = imageFileName
        self.thumbnailFileName = thumbnailFileName
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.byteSize = byteSize
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.formattedByteSize = ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .file)

        switch kind {
        case .text:
            let raw = textContent ?? ""
            self.characterCount = raw.count
            self.lineCount = Self.countLines(in: raw)
            self.previewLine = Self.makePreviewLine(from: raw)
        case .image:
            self.characterCount = 0
            self.lineCount = 0
            if let w = imageWidth, let h = imageHeight {
                self.previewLine = "图片 \(w) × \(h)"
            } else {
                self.previewLine = "图片"
            }
        }
    }

    private static func countLines(in text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var lines = 1
        for scalar in text.unicodeScalars where scalar == "\n" {
            lines += 1
        }
        return lines
    }

    private static func makePreviewLine(from raw: String) -> String {
        // Scan only a small prefix window so huge text entries remain O(1)
        let window = raw.prefix(400)
        var result = ""
        result.reserveCapacity(92)
        var lastWasSpace = true

        for ch in window {
            if ch.isNewline || ch == "\t" || ch.isWhitespace {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
            } else {
                result.append(ch)
                lastWasSpace = false
            }
            if result.count >= 91 {
                break
            }
        }

        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return "(空白文本)"
        }
        if trimmed.count > 90 {
            return String(trimmed.prefix(90)) + "…"
        }
        return trimmed
    }
}
