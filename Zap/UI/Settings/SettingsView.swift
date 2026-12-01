import AppKit
import SwiftUI

public struct SettingsView: View {
    @Bindable private var settings = AppSettings.shared

    public init() {}

    public var body: some View {
        TabView {
            GeneralSettingsTab(settings: settings)
                .tabItem {
                    Label("通用与快捷键", systemImage: "gearshape")
                }

            AppearanceSettingsTab(settings: settings)
                .tabItem {
                    Label("外观", systemImage: "textformat.size")
                }

            ClipboardSettingsTab(settings: settings)
                .tabItem {
                    Label("剪切板", systemImage: "doc.on.clipboard")
                }

            WebSearchSettingsTab(settings: settings)
                .tabItem {
                    Label("网页搜索", systemImage: "globe")
                }
        }
        .frame(width: 600, height: 470)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var settings: AppSettings
    @State private var isRefreshingApps = false
    @State private var appCount: Int = 0

    var body: some View {
        Form {
            Section("启动行为") {
                Toggle("开机自动启动 Zap", isOn: $settings.launchAtLogin)
            }

            Section("全局快捷键") {
                HotkeyRecorderView(
                    title: "呼出主启动器面板",
                    descriptor: $settings.launcherHotkey
                )

                HotkeyRecorderView(
                    title: "呼出剪切板历史面板",
                    descriptor: $settings.clipboardHotkey
                )

                HStack {
                    Spacer()
                    Button("恢复默认快捷键") {
                        settings.resetHotkeys()
                    }
                }
            }

            Section("应用索引") {
                HStack {
                    Text("已索引应用数量：\(appCount)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(isRefreshingApps ? "正在扫描…" : "重新扫描应用") {
                        isRefreshingApps = true
                        Task {
                            await AppIndexer.shared.refresh()
                            let snap = await AppIndexer.shared.snapshot()
                            appCount = snap.apps.count
                            isRefreshingApps = false
                        }
                    }
                    .disabled(isRefreshingApps)
                }
            }

            Section("功能快捷语法说明") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("• App 启动：输入首字母或拼音，↩ 启动，⌘↩ 在访达中显示")
                    Text("• 网页搜索：输入前缀 + 空格 + 搜索词，例如 gg swift")
                    Text("• 计算器：直接输入算式，例如 (12.5 + 30) * 2，↩ 复制算式与结果")
                    Text("• 汇率换算：输入 usd 100 或 usdt 100，显示实时人民币汇率及 ×/÷ 换算")
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            let snap = await AppIndexer.shared.snapshot()
            appCount = snap.apps.count
        }
    }
}

private struct AppearanceSettingsTab: View {
    @Bindable var settings: AppSettings
    @State private var availableFamilies: [String] = []

    var body: some View {
        Form {
            Section("主启动器缩放 (Zoom Level)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("缩放比例")
                        Spacer()
                        Text(String(format: "%.2f×", settings.launcherZoomLevel))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Slider(value: $settings.launcherZoomLevel, in: 0.70...1.50, step: 0.05)

                    Text("仅作用于主启动器面板，按矢量比例同步缩放输入框、候选列表与图标尺寸。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Section("面板字体") {
                Picker("字体家族", selection: $settings.launcherFontFamily) {
                    Text("系统默认 (SF Pro)").tag("")
                    Divider()
                    ForEach(availableFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }

                Picker("字体粗细", selection: $settings.launcherFontWeight) {
                    ForEach(LauncherFontWeight.allCases) { weight in
                        Text(weight.title).tag(weight)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Spacer()
                    Button("恢复默认外观") {
                        settings.resetAppearance()
                    }
                }
            }

            Section("实时效果预览") {
                let previewZoom = min(settings.launcherZoomLevel, 1.15)
                VStack(alignment: .leading, spacing: 0) {
                    Text("zap")
                        .font(settings.launcherSwiftUIFont(size: 28 * previewZoom))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                    Divider()
                        .opacity(0.35)

                    HStack(spacing: 10) {
                        Image(systemName: "bolt.circle.fill")
                            .font(.system(size: 26 * previewZoom))
                            .foregroundStyle(Color.white)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("活动监视器 / Activity Monitor")
                                .font(settings.launcherSwiftUIFont(size: 16 * previewZoom))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                            Text("/System/Applications/Utilities/Activity Monitor.app")
                                .font(settings.launcherSwiftUIFont(size: 10.5 * previewZoom, weightOverride: .regular))
                                .foregroundStyle(Color.white.opacity(0.8))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("↩")
                            .foregroundStyle(Color.white.opacity(0.85))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor)
                    )
                    .padding(6)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if availableFamilies.isEmpty {
                availableFamilies = NSFontManager.shared.availableFontFamilies.sorted()
            }
        }
    }
}

private struct ClipboardSettingsTab: View {
    @Bindable var settings: AppSettings
    @State private var itemCount: Int = 0
    @State private var showClearConfirm = false

    var body: some View {
        Form {
            Section("保留周期") {
                Picker("历史记录保留时间", selection: $settings.clipboardRetention) {
                    ForEach(ClipboardRetention.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Text("仅保存纯文本与图片，自动忽略文件拷贝与密码管理器敏感内容。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Section("存储管理") {
                HStack {
                    Text("当前已存储：\(itemCount) 条记录")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清空全部历史", role: .destructive) {
                        showClearConfirm = true
                    }
                    .disabled(itemCount == 0)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            itemCount = await ClipboardStore.shared.itemCount()
        }
        .confirmationDialog("确认清空所有剪切板历史记录？", isPresented: $showClearConfirm) {
            Button("确认清空", role: .destructive) {
                Task {
                    await ClipboardStore.shared.clearAll()
                    ClipboardImageCache.shared.clear()
                    itemCount = 0
                    ClipboardMonitor.shared.onItemsDidChange?()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作会删除所有已保存的文字记录和图片缓存，无法撤销。")
        }
    }
}

private struct WebSearchSettingsTab: View {
    @Bindable var settings: AppSettings
    @State private var editingRule: WebSearchRule?
    @State private var isAddingNew = false

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach($settings.webSearchRules) { $rule in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $rule.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.checkbox)

                        Text(rule.keyword)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.15))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.displayTitle)
                                .font(.system(size: 13, weight: .medium))
                            Text(rule.urlTemplate)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        Button("编辑") {
                            editingRule = rule
                        }
                        .buttonStyle(.borderless)

                        Button(role: .destructive) {
                            settings.webSearchRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 3)
                }
            }

            Divider()

            HStack {
                Button("恢复默认") {
                    settings.resetWebSearchDefaults()
                }
                Spacer()
                Button {
                    isAddingNew = true
                } label: {
                    Label("添加搜索引擎", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(12)
        }
        .sheet(isPresented: $isAddingNew) {
            WebSearchRuleEditorSheet(rule: nil) { newRule in
                settings.webSearchRules.append(newRule)
            }
        }
        .sheet(item: $editingRule) { rule in
            WebSearchRuleEditorSheet(rule: rule) { updated in
                if let idx = settings.webSearchRules.firstIndex(where: { $0.id == updated.id }) {
                    settings.webSearchRules[idx] = updated
                }
            }
        }
    }
}

private struct WebSearchRuleEditorSheet: View {
    let existingRule: WebSearchRule?
    let onSave: (WebSearchRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var keyword: String
    @State private var urlTemplate: String

    init(rule: WebSearchRule?, onSave: @escaping (WebSearchRule) -> Void) {
        self.existingRule = rule
        self.onSave = onSave
        _name = State(initialValue: rule?.name ?? "")
        _keyword = State(initialValue: rule?.keyword ?? "")
        _urlTemplate = State(initialValue: rule?.urlTemplate ?? "https://")
    }

    private var isValid: Bool {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        return !k.isEmpty && !k.contains(" ") && (u.hasPrefix("http://") || u.hasPrefix("https://"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existingRule == nil ? "添加自定义网页搜索" : "编辑网页搜索")
                .font(.headline)

            Form {
                TextField("关键词前缀 (必填，如 gg / amz)", text: $keyword)
                TextField("搜索网址 (必填，如 https://www.google.com/search?q={query})", text: $urlTemplate)
                TextField("显示名称 (可选，如 Google)", text: $name)
            }
            .formStyle(.grouped)

            Text("提示：使用 {query} 作为搜索词占位符；如果不写 {query}，搜索词会自动拼接在网址末尾。")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    let saved = WebSearchRule(
                        id: existingRule?.id ?? UUID(),
                        name: name,
                        keyword: keyword,
                        urlTemplate: urlTemplate,
                        isEnabled: existingRule?.isEnabled ?? true
                    )
                    onSave(saved)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 470)
    }
}
