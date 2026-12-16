import SwiftUI
import SwiftData
import MillaCore

/// 设置页：订阅源管理、排序权重、抽样参数。
struct SettingsView: View {

    @Environment(FeedRepository.self) private var repository
    @Environment(AppSettings.self) private var settings

    @State private var viewModel = SettingsViewModel()
    @State private var didLoad = false
    @State private var showsChangelog = false

    var body: some View {
        @Bindable var settings = settings

        Form {
            appearanceSection
            rankingSection(settings: _settings)
            defaultValuesSection(settings: _settings)
            sourcesSection
            newsSection
            aboutSection
            historySection
            changelogSection
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottomTrailing) {
            Button {
                viewModel.draftTitle = ""
                viewModel.draftURL = ""
                viewModel.isPresentingAddSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(settings.themeColor))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            }
            .accessibilityLabel("添加订阅源")
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $showsChangelog) {
            ChangelogView()
        }
        .sheet(isPresented: $viewModel.isPresentingAddSheet) {
            addSourceSheet
        }
        .alert("无法添加", isPresented: $viewModel.showsError, presenting: viewModel.errorText) { _ in
            Button("知道了", role: .cancel) {}
        } message: { text in
            Text(text)
        }
        .onAppear {
            viewModel.load(repository: repository)
        }
    }

    // MARK: Sections

    private var appearanceSection: some View {
        Section("外观") {
            Picker("界面外观", selection: Binding(
                get: { settings.appearanceMode },
                set: { settings.appearanceMode = $0 }
            )) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 10) {
                Text("主题色")
                    .font(.subheadline)
                HStack(spacing: 14) {
                    ForEach(ThemeColor.allCases) { theme in
                        let isSelected = settings.themeColorKey == theme.rawValue
                        Button {
                            settings.themeColorKey = theme.rawValue
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(theme.color)
                                    .frame(width: 30, height: 30)
                                if isSelected {
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: 2.5)
                                        .frame(width: 30, height: 30)
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Color.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(theme.name)
                    }
                }
            }
            .padding(.vertical, 4)

            Picker("设置按钮位置", selection: Binding(
                get: { settings.settingsButtonOnLeft },
                set: { settings.settingsButtonOnLeft = $0 }
            )) {
                Text("靠右").tag(false)
                Text("靠左").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func rankingSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("质量权重")
                    Spacer()
                    Text(String(format: "%.2f", settings.qualityWeight.wrappedValue))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: settings.qualityWeight, in: 0...1, step: 0.05)
                Text("新鲜度权重自动补为 \(String(format: "%.2f", 1 - settings.qualityWeight.wrappedValue))，排序前会再做归一化。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Stepper(value: settings.recencyHalfLifeHours,
                    in: 6...72, step: 6) {
                HStack {
                    Text("新鲜度半衰期")
                    Spacer()
                    Text("\(Int(settings.recencyHalfLifeHours.wrappedValue)) 小时")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("文章质量混合")
                    Spacer()
                    Text(String(format: "%.2f", settings.contentQualityMix.wrappedValue))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: settings.contentQualityMix, in: 0...0.6, step: 0.05)
                Text("0 表示只按订阅源质量分排序；调高后正文更长、有封面与作者的单篇文章更容易靠前。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("按时段调整排序侧重", isOn: settings.enableTimeOfDayPreset)

            Toggle("随机加权抽样", isOn: settings.stochasticSampling)

            Toggle("参数变更后重排现有内容", isOn: settings.rerankOnParameterChange)

            Button {
                settings.rerankRequested.wrappedValue = true
            } label: {
                HStack {
                    Text("立即重排一次")
                    Spacer()
                    if settings.rerankRequested.wrappedValue {
                        Text("返回首页后生效")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("信息流排序")
        } footer: {
            Text("默认 质量 0.6 / 新鲜度 0.4；抽样默认使用确定性 Top-K，结果稳定可回归。默认只对新增文章排序，打开上面的开关或点「立即重排一次」才会重排已有内容。")
        }
    }

    @ViewBuilder
    private func defaultValuesSection(settings: Bindable<AppSettings>) -> some View {
        Section("新订阅源默认参数") {
            Stepper(value: settings.defaultDailyLimit, in: 1...30) {
                HStack {
                    Text("每日最大条数")
                    Spacer()
                    Text("\(settings.defaultDailyLimit.wrappedValue)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Stepper(value: settings.defaultSampleSize, in: 1...20) {
                HStack {
                    Text("每日抽样数")
                    Spacer()
                    Text("\(settings.defaultSampleSize.wrappedValue)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            VStack(alignment: .leading) {
                HStack {
                    Text("默认质量分")
                    Spacer()
                    Text(String(format: "%.2f", settings.defaultQualityScore.wrappedValue))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: settings.defaultQualityScore, in: 0.1...1, step: 0.05)
            }
        }
    }

    private var sourcesSection: some View {
        Section {
            if viewModel.sources.isEmpty {
                Text("还没有订阅源，点击右下角 + 添加 RSS / Atom 地址。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(viewModel.sources, id: \.uuid) { source in
                NavigationLink {
                    FeedSourceEditView(
                        source: source,
                        repository: repository,
                        onChanged: { viewModel.load(repository: repository) },
                        onDeleted: { viewModel.load(repository: repository) }
                    )
                } label: {
                    HStack {
                        Circle()
                            .fill(source.isEnabled ? settings.themeColor : Color.gray.opacity(0.4))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title)
                                .font(.body)
                            Text(source.urlString)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                }
            }
            .onDelete { offsets in
                viewModel.delete(at: offsets, repository: repository)
            }
        } header: {
            Text("订阅源（\(viewModel.sources.count)）")
        }
    }

    private var newsSection: some View {
        Section {
            Picker("多来源条目", selection: Binding(
                get: { settings.newsOpenPrimarySourceDirectly },
                set: { settings.newsOpenPrimarySourceDirectly = $0 }
            )) {
                Text("弹出来源列表").tag(false)
                Text("默认来源打开").tag(true)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("每日新闻")
        } footer: {
            Text("「弹出来源列表」：点击条目后自己选平台；「默认来源打开」：直接使用标题下方显示的来源（如「今日头条 等 5 个来源」的今日头条）。")
        }
    }

    private var aboutSection: some View {
        Section("关于") {
            Toggle("启动时自动刷新", isOn: Binding(
                get: { settings.refreshOnLaunch },
                set: { settings.refreshOnLaunch = $0 }
            ))
            HStack {
                Text("版本")
                Spacer()
                Text(Self.appVersion)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var historySection: some View {
        Section {
            NavigationLink {
                HistoryView()
            } label: {
                Label("历史文章", systemImage: "archivebox")
            }
            .accessibilityLabel("查看历史文章")
        } footer: {
            Text("信息流只展示最新的 \(HomeViewModel.timelineLimit) 条，更早的文章按日期归档在这里。")
        }
    }

    private var changelogSection: some View {
        Section {
            Button {
                showsChangelog = true
            } label: {
                HStack {
                    Label("更新日志", systemImage: "clock.arrow.circlepath")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityLabel("查看更新日志")
        }
    }

    private var addSourceSheet: some View {
        NavigationStack {
            Form {
                Section("订阅源信息") {
                    TextField("名称（可选）", text: $viewModel.draftTitle)
                    TextField("https://example.com/feed.xml", text: $viewModel.draftURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Text("添加后会立即尝试拉取；每日条数、抽样数和质量分可在订阅源详情中调整。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加订阅源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { viewModel.isPresentingAddSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        viewModel.addDraft(repository: repository, settings: settings)
                    }
                    .disabled(viewModel.draftURL.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    /// 优先使用随包的更新日志里的最新版本号，保证设置页与发版记录一致；
    /// 更新日志缺失时回退到 Info.plist 的版本号。
    static var appVersion: String {
        let changelogVersion = ChangelogDocument.latestVersion
        let version = changelogVersion.isEmpty
            ? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0")
            : changelogVersion
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - 单个订阅源编辑

private struct FeedSourceEditView: View {

    @Bindable var source: StoredFeedSource
    let repository: FeedRepository
    let onChanged: () -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isEditingName: Bool

    var body: some View {
        Form {
            Section("订阅源") {
                Toggle("启用该订阅源", isOn: Binding(
                    get: { source.isEnabled },
                    set: { source.isEnabled = $0; save() }
                ))
                TextField("名称", text: Binding(
                    get: { source.title },
                    set: { source.title = $0; save() }
                ))
                .focused($isEditingName)
                Text(source.urlString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("每日更新") {
                Stepper(value: binding(\.dailyLimit), in: 0...30) {
                    HStack {
                        Text("每日最大条数")
                        Spacer()
                        Text(source.dailyLimit == 0 ? "不限" : "\(source.dailyLimit)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Stepper(value: binding(\.sampleSize), in: 0...20) {
                    HStack {
                        Text("每日抽样数")
                        Spacer()
                        Text(source.sampleSize == 0 ? "同最大条数" : "\(source.sampleSize)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("质量评分")
                        Spacer()
                        Text(String(format: "%.2f", source.qualityScore))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: binding(\.qualityScore), in: 0.1...1, step: 0.05)
                }
            } header: {
                Text("质量权重")
            } footer: {
                Text("质量分越高，该源在综合排序中的竞争力越强。")
            }

            Section {
                Picker("筛选侧重", selection: Binding(
                    get: { source.focus },
                    set: { source.focus = $0; save() }
                )) {
                    ForEach(SourceFocus.allCases, id: \.self) { focus in
                        Text(focus.title).tag(focus)
                    }
                }
                .pickerStyle(.segmented)
                Text(source.focus.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("筛选侧重")
            } footer: {
                Text("时效优先适合新闻快讯类订阅源；深度优先适合长文、思考类订阅源。")
            }

            if let lastFetched = source.lastFetchedAt {
                Section("状态") {
                    LabeledContent("最近成功更新") {
                        Text(DateFormatting.relativeText(from: lastFetched))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    repository.deleteSource(source)
                    onDeleted()
                    dismiss()
                } label: {
                    Label("删除订阅源", systemImage: "trash")
                }
            }
        }
        .navigationTitle(source.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        // 点击输入框以外的区域 / 滑动列表时收起键盘。
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture { isEditingName = false }
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StoredFeedSource, Value>)
        -> Binding<Value> {
        Binding(
            get: { source[keyPath: keyPath] },
            set: { source[keyPath: keyPath] = $0; save() }
        )
    }

    private func save() {
        repository.persistPendingChanges()
        onChanged()
    }
}
