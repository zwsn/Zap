import AppKit
import SwiftUI

public struct ResultRowView: View {
    public let result: SearchResult
    public let isSelected: Bool

    public var body: some View {
        HStack(spacing: 12) {
            leadingIcon
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.system(size: titleFontSize, weight: isHighlightKind ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)

                Text(result.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.82) : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if let badge = result.badge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
            }

            if isSelected {
                Text("↩")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: LauncherViewModel.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .contentShape(Rectangle())
    }

    private var isHighlightKind: Bool {
        switch result.kind {
        case .calculator, .currency:
            return true
        default:
            return false
        }
    }

    private var titleFontSize: CGFloat {
        switch result.kind {
        case .calculator: return 16
        case .currency: return 15
        default: return 14
        }
    }

    @ViewBuilder
    private var leadingIcon: some View {
        switch result.kind {
        case .app(let app):
            Image(nsImage: IconCache.shared.icon(forAppPath: app.path, size: 32))
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)

        case .webSearch:
            symbolBadge(systemName: "globe", color: .blue)

        case .calculator:
            symbolBadge(systemName: "equal.circle.fill", color: .orange)

        case .currency:
            symbolBadge(systemName: "dollarsign.arrow.circlepath", color: .green)

        case .currencyStatus(_, _, let isError):
            symbolBadge(
                systemName: isError ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath",
                color: isError ? .red : .teal
            )
        }
    }

    private func symbolBadge(systemName: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.2) : color.opacity(0.15))
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : color)
        }
    }
}
