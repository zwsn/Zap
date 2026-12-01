import SwiftUI

public struct LauncherView: View {
    @Bindable public var viewModel: LauncherViewModel

    public var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 14)

            VStack(spacing: 0) {
                searchHeader

                if !viewModel.results.isEmpty {
                    Divider()
                        .opacity(0.35)

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, item in
                                    ResultRowView(result: item, isSelected: index == viewModel.selectedIndex)
                                        .id(item.id)
                                        .onTapGesture {
                                            viewModel.selectedIndex = index
                                            viewModel.execute(result: item)
                                        }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }
                        .onChange(of: viewModel.selectedIndex) { _, newIndex in
                            if viewModel.results.indices.contains(newIndex) {
                                withAnimation(.easeOut(duration: 0.08)) {
                                    proxy.scrollTo(viewModel.results[newIndex].id, anchor: .center)
                                }
                            }
                        }
                    }

                    footerBar
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
        )
    }

    private var searchHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.secondary)

            InstantSearchField(
                text: $viewModel.query,
                placeholder: "搜索应用、网页前缀 (gg …)、算式或 USD/USDT 汇率…",
                fontSize: 19,
                focusTrigger: viewModel.focusTrigger,
                onMoveUp: { viewModel.moveSelectionUp() },
                onMoveDown: { viewModel.moveSelectionDown() },
                onSubmit: { isCmd in viewModel.executeSelected(isCommandPressed: isCmd) },
                onCancel: { viewModel.onDismiss?() }
            )

            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: LauncherViewModel.searchBarHeight)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Text(footerHint)
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
            Spacer()
            Text("↑↓ 选择 · ↩ 执行 · Esc 关闭")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary.opacity(0.85))
        }
        .padding(.horizontal, 14)
        .frame(height: LauncherViewModel.footerHeight)
        .background(Color.primary.opacity(0.03))
    }

    private var footerHint: String {
        guard viewModel.results.indices.contains(viewModel.selectedIndex) else { return "Zap" }
        switch viewModel.results[viewModel.selectedIndex].kind {
        case .app:
            return "↩ 启动应用 · ⌘↩ 在访达中显示"
        case .webSearch:
            return "↩ 打开浏览器搜索"
        case .calculator:
            return "↩ 复制算式及结果 · ⌘↩ 仅复制结果"
        case .currency:
            return "↩ 复制数值到剪切板"
        case .currencyStatus:
            return "USD / USDT 实时汇率 (目标: CNY)"
        }
    }
}
