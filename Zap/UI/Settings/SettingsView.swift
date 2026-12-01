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

            ClipboardSettingsTab(settings: settings)
                .tabItem {
                    Label("剪切板", systemImage: "doc.on.clipboard")
                }

            WebSearchSettingsTab(settings: settings)
                .tabItem {
                    Label("网页搜索", systemImage: "globe")
                }
        }
        .frame(width: 580, height: 430)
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
                    Text("• 网页搜索：输入前缀 + 空格 + 搜索词，例如 gg swift")
                    Text("• 计算器：直接输入算式，例如 (12.5 + 30) * 2，回车复制算式与结果")
                    Text("• 汇率换算：输入 usd 100 或 usdt 100，自动显示最新人民币汇率及 ×/÷ 换算")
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
