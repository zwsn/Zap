import SwiftUI

public struct LauncherView: View {
    @Bindable public var viewModel: LauncherViewModel
    @Bindable private var settings = AppSettings.shared
    @Namespace private var selectionNamespace

    public var body: some View {
        let zoom = settings.launcherZoomLevel
        let cardWidth = LauncherViewModel.scaledWidth(zoom: zoom)
        let searchHeight = LauncherViewModel.scaledSearchBarHeight(zoom: zoom)
        let rowHeight = LauncherViewModel.scaledRowHeight(zoom: zoom)
        let cornerRadius = round(14 * min(max(zoom, 0.85), 1.25))
        let hasResults = !viewModel.results.isEmpty
        let rawListHeight = hasResults ? CGFloat(viewModel.results.count) * rowHeight + 12 : 0
        let listHeight = min(rawListHeight, viewModel.maxListHeight)

        VStack(spacing: 0) {
            ZStack {
                VisualEffectBackground(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    cornerRadius: cornerRadius
                )

                VStack(spacing: 0) {
                    // Ultra-minimalist search bar (no icon, no placeholder, no clear button)
                    HStack(spacing: 0) {
                        InstantSearchField(
                            text: $viewModel.query,
                            placeholder: "",
                            font: settings.launcherNSFont(size: LauncherViewModel.baseSearchFontSize * zoom),
                            focusTrigger: viewModel.focusTrigger,
                            selectAllOnFocus: viewModel.selectAllOnFocus,
                            onMoveUp: { viewModel.moveSelectionUp() },
                            onMoveDown: { viewModel.moveSelectionDown() },
                            onSubmit: { isCmd in viewModel.executeSelected(isCommandPressed: isCmd) },
                            onCancel: { viewModel.onDismiss?(.cancel) }
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, round(22 * zoom))
                    .frame(height: searchHeight)

                    // Smoothly expanding & collapsing result drawer
                    VStack(spacing: 0) {
                        if hasResults {
                            Divider()
                                .opacity(0.32)

                            ScrollViewReader { proxy in
                                ScrollView(.vertical, showsIndicators: false) {
                                    LazyVStack(spacing: 2) {
                                        ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, item in
                                            ResultRowView(
                                                result: item,
                                                isSelected: index == viewModel.selectedIndex,
                                                zoom: zoom,
                                                selectionNamespace: selectionNamespace
                                            )
                                            .id(item.id)
                                            .onTapGesture {
                                                viewModel.selectedIndex = index
                                                viewModel.execute(result: item)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, round(8 * zoom))
                                    .padding(.vertical, 6)
                                    .animation(
                                        .spring(response: 0.13, dampingFraction: 0.92),
                                        value: viewModel.selectedIndex
                                    )
                                }
                                .onChange(of: viewModel.selectedIndex) { _, newIndex in
                                    if viewModel.results.indices.contains(newIndex) {
                                        withAnimation(.easeOut(duration: 0.1)) {
                                            proxy.scrollTo(viewModel.results[newIndex].id, anchor: .center)
                                        }
                                    }
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .frame(height: listHeight)
                    .clipped()
                }
            }
            .frame(width: cardWidth, height: searchHeight + (hasResults ? 1 + listHeight : 0))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 16, x: 0, y: 8)
            .shadow(color: Color.black.opacity(0.08), radius: 2.5, x: 0, y: 1)
            .animation(.spring(response: 0.20, dampingFraction: 0.88), value: listHeight)
            .panelMotion(phase: viewModel.visibilityPhase, anchor: UnitPoint(x: 0.5, y: 0.15))

            Spacer(minLength: 0)
        }
        .padding(PanelCoordinator.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
