import SwiftUI
import UIKit
import MillaCore

/// 每日新闻页：热摸爽首页榜单（综合 = 头条下方从 1 开始的完整列表），
/// 「正在升温」只在综合页展示；每次打开都在后台刷新，先展示缓存。
struct DailyNewsView: View {

    /// 新闻 Tab 当前是否被选中（Tab 常驻内存，靠它感知重新打开）。
    let isActive: Bool
    let onTapSettings: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings

    @State private var viewModel = DailyNewsViewModel()
    @State private var selectedLink: SafariLink?
    @State private var hasLoaded = false

    var body: some View {
        @Bindable var viewModel = viewModel
        VStack(spacing: 0) {
            header
            categoryChips

            if viewModel.categories.isEmpty, viewModel.isRefreshing {
                generatingBlock
            } else if viewModel.categories.isEmpty, let message = viewModel.emptyMessage {
                EmptyStateView(
                    systemImage: "newspaper",
                    title: "暂时没有每日新闻",
                    message: message
                ) {}
            } else {
                pagedCategories
            }
        }
        .background(AppColors.screenBackground)
        .task {
            // 首次进入：先展示缓存，再后台刷新
            await viewModel.load()
            hasLoaded = true
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            Task { await viewModel.refresh() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, isActive else { return }
            Task { await viewModel.refresh() }
        }
        .onAppear {
            // 从本 Tab 内的设置页 / 文章返回时也刷新
            guard hasLoaded else { return }
            Task { await viewModel.refresh() }
        }
        .sheet(item: $selectedLink) { link in
            SafariView(url: link.url)
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            if settings.settingsButtonOnLeft {
                settingsButton
            }
            Text("每日新闻")
                .font(.title3.weight(.bold))
                .foregroundStyle(AppColors.primaryText)
            Spacer()
            // 与设置按钮同高（36pt）居中，保证转圈/时间与齿轮垂直对齐。
            Group {
                if viewModel.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else if let fetchedAt = viewModel.fetchedAt {
                    Text(DateFormatting.relativeText(from: fetchedAt) + "更新")
                        .font(.caption)
                        .foregroundStyle(AppColors.tertiaryText)
                }
            }
            .frame(height: 36, alignment: .center)
            if !settings.settingsButtonOnLeft {
                settingsButton
            }
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.top, AppSpacing.bannerTop)
        .padding(.bottom, AppSpacing.bannerBottom)
    }

    private var settingsButton: some View {
        Button(action: onTapSettings) {
            Image(systemName: "gearshape")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppColors.primaryText)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("设置")
    }

    private var generatingBlock: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("正在抓取热榜…")
                .font(.subheadline)
                .foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.categories) { category in
                    let isSelected = category.key == viewModel.selectedCategoryKey
                    Button {
                        viewModel.selectCategory(category.key)
                    } label: {
                        Text(category.label)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.white : AppColors.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(
                                    isSelected ? settings.themeColor : AppColors.cardBackground
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("分类：\(category.label)")
                }
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
        }
        .padding(.bottom, 8)
    }

    /// 分类分页：每个分类一页，左右滑动切换（iOS 原生分页拖动感）。
    private var pagedCategories: some View {
        TabView(selection: $viewModel.selectedCategoryKey) {
            ForEach(viewModel.categories) { category in
                CategoryEntriesPage(
                    events: viewModel.events(for: category.key),
                    rising: category.key == DailyNewsViewModel.combinedKey
                        ? viewModel.rising
                        : [],
                    isLoading: viewModel.isLoading(category.key),
                    onSelect: { url in selectedLink = SafariLink(url: url) },
                    onLoad: { await viewModel.ensureCategoryLoaded(category.key) },
                    onRefresh: { await viewModel.refresh(force: true) }
                )
                .tag(category.key)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
}

// MARK: - Safari 链接

private struct SafariLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - 单分类条目页

private struct CategoryEntriesPage: View {

    let events: [RemoShuangRanked.Entry]
    let rising: [RemoShuangRanked.Rising]
    let isLoading: Bool
    let onSelect: (URL) -> Void
    /// 页面出现时确保该分类已加载（缓存缺失时自愈）。
    let onLoad: () async -> Void
    /// 下拉刷新回调（强制抓取，绕过 60 秒节流）。
    let onRefresh: () async -> Void

    @Environment(AppSettings.self) private var settings

    /// 等待选择来源的条目（弹出来源列表）。
    @State private var sourcePickerEntry: RemoShuangRanked.Entry?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: AppSpacing.stackVertical) {
                if !rising.isEmpty {
                    risingCard
                }
                if events.isEmpty, isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    eventRow(event, index: index)
                        // 锚定在点击的条目上，系统按页面位置自动选择向上/向下弹出。
                        .popover(isPresented: isPickingSources(for: event)) {
                            sourceList(for: event)
                                .presentationCompactAdaptation(.popover)
                        }
                }
            }
            .padding(.bottom, 24)
        }
        .refreshable { await onRefresh() }
        .task { await onLoad() }
    }

    private func isPickingSources(for event: RemoShuangRanked.Entry) -> Binding<Bool> {
        Binding(
            get: { sourcePickerEntry?.id == event.id },
            set: { if !$0 { sourcePickerEntry = nil } }
        )
    }

    /// 来源选择列表：字号与新闻条目正文一致，深色模式下同样清晰。
    private func sourceList(for event: RemoShuangRanked.Entry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(event.sources.enumerated()), id: \.element.id) { index, source in
                Button {
                    sourcePickerEntry = nil
                    onSelect(source.url)
                } label: {
                    HStack(spacing: 8) {
                        Text(source.name)
                            .font(.body)
                            .foregroundStyle(AppColors.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        Image(systemName: "arrow.up.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.tertiaryText)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index < event.sources.count - 1 {
                    Divider().padding(.leading, 20)
                }
            }
        }
        .frame(width: 250)
    }

    // MARK: 正在升温

    private var risingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text("正在升温")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.primaryText)
                Spacer()
                Text("\(rising.count) 条")
                    .font(.caption2)
                    .foregroundStyle(AppColors.tertiaryText)
            }
            .padding(.horizontal, AppSpacing.cardInner)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(Array(rising.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .padding(.leading, AppSpacing.cardInner + 20)
                }
                risingRow(item, index: index)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let url = item.link { onSelect(url) }
                    }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius, style: .continuous)
                .fill(AppColors.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: AppSpacing.cornerRadius, style: .continuous)
                        .fill(Color.orange.opacity(0.07))
                )
        )
        .padding(.horizontal, AppSpacing.screenHorizontal)
    }

    private func risingRow(_ item: RemoShuangRanked.Rising, index: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.orange)
                .frame(width: 20)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.body)
                    .foregroundStyle(AppColors.primaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .contextMenu {
                        Button("复制标题", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = item.title
                        }
                    }

                HStack(spacing: 8) {
                    Text("↑ \(item.risePercent)%")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                    Text("\(item.sourceCount) 来源")
                        .font(.caption)
                        .foregroundStyle(AppColors.tertiaryText)
                    if item.newSources > 0 {
                        Text("新增 \(item.newSources) 个")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if let date = item.firstSeenDate {
                        Text(DateFormatting.relativeText(from: date) + "首次出现")
                            .font(.caption)
                            .foregroundStyle(AppColors.tertiaryText)
                    }
                    Spacer(minLength: 0)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppSpacing.cardInner)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityLabel("正在升温：\(item.title)")
    }

    // MARK: 榜单条目

    private func eventRow(_ event: RemoShuangRanked.Entry, index: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(index < 3 ? Color.white : AppColors.secondaryText)
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(
                        index < 3 ? settings.themeColor : AppColors.screenBackground
                    )
                )
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 5) {
                Text(event.title)
                    .font(.body)
                    .foregroundStyle(AppColors.primaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .contextMenu {
                        Button("复制标题", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = event.title
                        }
                    }
                HStack(spacing: 6) {
                    Text(sourceText(event))
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(settings.themeColor)
                    if !event.heat.isEmpty {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(AppColors.tertiaryText)
                        Text(event.heat)
                            .font(.caption)
                            .foregroundStyle(AppColors.tertiaryText)
                    }
                    Spacer()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.cardInner)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.cardBackground)
        .clipShape(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius, style: .continuous)
        )
        .shadow(color: .black.opacity(0.06), radius: AppSpacing.shadowRadius, x: 0, y: 3)
        .contentShape(Rectangle())
        .onTapGesture {
            open(event)
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .accessibilityLabel("第 \(index + 1) 条：\(event.title)")
    }

    /// 设置选「默认来源打开」时直接用主来源链接；
    /// 否则多个可查看来源弹出来源列表，只有一个时直接打开。
    private func open(_ event: RemoShuangRanked.Entry) {
        if settings.newsOpenPrimarySourceDirectly, let url = event.link {
            onSelect(url)
            return
        }
        if event.sources.count > 1 {
            sourcePickerEntry = event
        } else if let url = event.sources.first?.url ?? event.link {
            onSelect(url)
        }
    }

    /// "东方财富 等 6 个来源"
    private func sourceText(_ event: RemoShuangRanked.Entry) -> String {
        event.sourceCount > 1
            ? "\(event.sourceName) 等 \(event.sourceCount) 个来源"
            : event.sourceName
    }
}
