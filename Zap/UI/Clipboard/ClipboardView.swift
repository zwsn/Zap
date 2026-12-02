import AppKit
import SwiftUI

public struct ClipboardView: View {
    @Bindable public var viewModel: ClipboardViewModel

    public var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 14)

            VStack(spacing: 0) {
                topBar

                Divider()
                    .opacity(0.35)

                HStack(spacing: 0) {
                    historyList
                        .frame(width: 295)

                    Divider()
                        .opacity(0.35)

                    previewPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider()
                    .opacity(0.35)

                footerBar
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 16, x: 0, y: 8)
        .shadow(color: Color.black.opacity(0.08), radius: 2.5, x: 0, y: 1)
        .panelMotion(phase: viewModel.visibilityPhase, anchor: .center)
        .padding(PanelCoordinator.shadowPadding)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.secondary)

            InstantSearchField(
                text: $viewModel.searchQuery,
                placeholder: "搜索剪切板历史记录…",
                font: NSFont.systemFont(ofSize: 15, weight: .regular),
                focusTrigger: viewModel.focusTrigger,
                onMoveUp: { viewModel.moveSelectionUp() },
                onMoveDown: { viewModel.moveSelectionDown() },
                onSubmit: { _ in viewModel.copySelected() },
                onCancel: { viewModel.onDismiss?(.cancel) },
                onDeleteSelected: { viewModel.deleteSelected() }
            )
            .fixedSize(horizontal: false, vertical: true)

            Picker("", selection: $viewModel.filter) {
                ForEach(ClipboardFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 152)
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
    }

    private var historyList: some View {
        Group {
            if viewModel.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                    Text(viewModel.searchQuery.isEmpty ? "暂无剪切板记录" : "未找到匹配内容")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                                ClipboardRowView(
                                    item: item,
                                    isSelected: index == viewModel.selectedIndex
                                )
                                .id(item.id)
                                .onTapGesture(count: 2) {
                                    viewModel.selectedIndex = index
                                    viewModel.copy(item: item)
                                }
                                .onTapGesture {
                                    viewModel.selectedIndex = index
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: viewModel.selectedIndex) { _, newIndex in
                        if viewModel.items.indices.contains(newIndex) {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(viewModel.items[newIndex].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var previewPane: some View {
        if let item = viewModel.selectedItem {
            VStack(spacing: 0) {
                Group {
                    switch item.kind {
                    case .text:
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(item.textContent ?? "")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                        }
                    case .image:
                        ZStack {
                            Color.primary.opacity(0.04)
                            if let image = ClipboardImageCache.shared.fullImage(for: item) {
                                Image(nsImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .padding(14)
                            } else {
                                Text("无法加载图片")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                    .opacity(0.3)

                metadataBar(for: item)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                Text("选择一条记录以预览详情")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func metadataBar(for item: ClipboardItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(
                    "创建时间：\(ClipboardViewModel.formatExactDate(item.createdAt))",
                    systemImage: "clock"
                )
                .font(.system(size: 11.5))
                .foregroundStyle(Color.secondary)

                Spacer()

                Text(ClipboardViewModel.formatRelativeDate(item.createdAt))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary.opacity(0.85))
            }

            HStack(spacing: 12) {
                switch item.kind {
                case .text:
                    let text = item.textContent ?? ""
                    let lines = text.components(separatedBy: .newlines).count
                    Text("纯文本 · \(text.count) 字符 · \(lines) 行 · \(item.formattedByteSize)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary.opacity(0.85))
                case .image:
                    let dim = (item.imageWidth != nil && item.imageHeight != nil)
                        ? "\(item.imageWidth!) × \(item.imageHeight!) px · "
                        : ""
                    Text("图片 · \(dim)\(item.formattedByteSize)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary.opacity(0.85))
                }
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.03))
    }

    private var footerBar: some View {
        HStack {
            Text("共 \(viewModel.items.count) 条 · 保留期：\(AppSettings.shared.clipboardRetention.title)")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
            Spacer()
            Text("↑↓ 预览 · ↩ 重新复制 · ⌘⌫ 删除 · Esc 关闭")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary.opacity(0.85))
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(Color.primary.opacity(0.03))
    }
}

private struct ClipboardRowView: View {
    let item: ClipboardItem
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            leadingThumbnail
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.previewLine)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)

                Text(ClipboardViewModel.formatRelativeDate(item.createdAt))
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leadingThumbnail: some View {
        switch item.kind {
        case .text:
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.07))
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
            }
        case .image:
            if let thumb = ClipboardImageCache.shared.thumbnail(for: item) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.2) : Color.blue.opacity(0.15))
                    Image(systemName: "photo")
                        .font(.system(size: 13))
                        .foregroundStyle(isSelected ? Color.white : Color.blue)
                }
            }
        }
    }
}
