import AppKit
import SwiftUI

public struct ResultRowView: View {
    public let result: SearchResult
    public let isSelected: Bool
    public let zoom: Double
    public let selectionNamespace: Namespace.ID

    private var settings: AppSettings { AppSettings.shared }

    public var body: some View {
        let rowHeight = LauncherViewModel.scaledRowHeight(zoom: zoom)
        let iconSize = LauncherViewModel.scaledIconSize(zoom: zoom)
        let hPadding = round(14 * zoom)
        let spacing = round(14 * zoom)

        HStack(spacing: spacing) {
            leadingIcon(size: iconSize)
                .frame(width: iconSize, height: iconSize)

            VStack(alignment: .leading, spacing: max(2, round(2.5 * zoom))) {
                Text(result.title)
                    .font(settings.launcherSwiftUIFont(size: titleFontSize * zoom))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)

                Text(result.subtitle)
                    .font(settings.launcherSwiftUIFont(
                        size: LauncherViewModel.baseSubtitleFontSize * zoom,
                        weightOverride: .regular
                    ))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.82) : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if let badge = result.badge {
                Text(badge)
                    .font(.system(size: max(10, round(11.5 * zoom)), weight: .medium, design: .rounded))
                    .padding(.horizontal, round(8 * zoom))
                    .padding(.vertical, round(3 * zoom))
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
            }

            if isSelected {
                Text("↩")
                    .font(.system(size: round(15 * zoom), weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.88))
            }
        }
        .padding(.horizontal, hPadding)
        .frame(height: rowHeight)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: round(10 * zoom), style: .continuous)
                    .fill(Color.accentColor)
                    .matchedGeometryEffect(id: "zapSelection", in: selectionNamespace)
            }
        }
        .contentShape(Rectangle())
    }

    private var titleFontSize: CGFloat {
        switch result.kind {
        case .calculator, .currency:
            return LauncherViewModel.baseHighlightTitleFontSize
        default:
            return LauncherViewModel.baseTitleFontSize
        }
    }

    @ViewBuilder
    private func leadingIcon(size: CGFloat) -> some View {
        switch result.kind {
        case .app(let app):
            let requestPx = max(32, ceil(size))
            Image(nsImage: IconCache.shared.icon(forAppPath: app.path, size: requestPx))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)

        case .openURL:
            symbolBadge(systemName: "safari.fill", color: .blue, size: size)

        case .webSearch:
            symbolBadge(systemName: "globe", color: .blue, size: size)

        case .fallbackGoogleSearch:
            if let chromeURL = LauncherViewModel.googleChromeURL() {
                let requestPx = max(32, ceil(size))
                Image(nsImage: IconCache.shared.icon(forAppPath: chromeURL.path, size: requestPx))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                symbolBadge(systemName: "magnifyingglass", color: .blue, size: size)
            }

        case .calculator:
            symbolBadge(systemName: "equal.circle.fill", color: .orange, size: size)

        case .currency:
            symbolBadge(systemName: "dollarsign.arrow.circlepath", color: .green, size: size)

        case .currencyStatus(_, _, let isError):
            symbolBadge(
                systemName: isError ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath",
                color: isError ? .red : .teal,
                size: size
            )
        }
    }

    private func symbolBadge(systemName: String, color: Color, size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: round(size * 0.24), style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.2) : color.opacity(0.15))
            Image(systemName: systemName)
                .font(.system(size: round(size * 0.48), weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : color)
        }
    }
}
