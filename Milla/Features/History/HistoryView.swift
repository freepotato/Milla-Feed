import SwiftUI
import Observation
import MillaCore

/// 历史文章：信息流只展示最新的 30 条，其余数据保留并按日期归档在这里。
struct HistoryView: View {

    @Environment(FeedRepository.self) private var repository
    @Environment(AppRouter.self) private var router

    @State private var viewModel = HistoryViewModel()
    @State private var selectedDay: Date?

    /// 筛选条当前显示的标题：选中的分组标题，或"全部"。
    private var currentFilterTitle: String {
        guard let selectedDay,
              let section = viewModel.section(for: selectedDay) else {
            return "全部"
        }
        return section.title
    }

    var body: some View {
        ScrollView {
            if viewModel.sections.isEmpty {
                EmptyStateView(
                    systemImage: "archivebox",
                    title: "还没有归档文章",
                    message: "信息流只展示最新的 \(HomeViewModel.timelineLimit) 条，更早的文章会按日期归档在这里。"
                )
                .padding(.top, 60)
            } else {
                LazyVStack(alignment: .leading, spacing: AppSpacing.stackVertical) {
                    dateFilter
                    if let selectedDay,
                       let section = viewModel.section(for: selectedDay) {
                        dayHeader(section)
                        articleRows(for: section)
                    } else if selectedDay != nil {
                        Text("这一天没有归档文章")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.tertiaryText)
                            .padding(.horizontal, AppSpacing.screenHorizontal)
                            .padding(.top, 4)
                    } else {
                        ForEach(viewModel.sections) { section in
                            dayHeader(section)
                            articleRows(for: section)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .background(AppColors.screenBackground)
        .navigationTitle("历史文章")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            viewModel.load(repository: repository)
        }
    }

    /// 顶部日期筛选条：菜单里只列出真正有归档文章的天，选不到空日期。
    private var dateFilter: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppColors.secondaryText)
            Menu {
                Button {
                    selectedDay = nil
                } label: {
                    if selectedDay == nil {
                        Label("全部文章", systemImage: "checkmark")
                    } else {
                        Text("全部文章")
                    }
                }
                ForEach(viewModel.sections) { section in
                    if let day = section.day {
                        let isSelected = selectedDay.map {
                            Calendar.current.isDate($0, inSameDayAs: day)
                        } ?? false
                        Button {
                            selectedDay = day
                        } label: {
                            if isSelected {
                                Label("\(section.title) · \(section.items.count) 篇",
                                      systemImage: "checkmark")
                            } else {
                                Text("\(section.title) · \(section.items.count) 篇")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(currentFilterTitle)
                        .font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(AppColors.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppColors.cardBackground)
                .clipShape(Capsule())
            }
            .accessibilityLabel("选择日期")
            Spacer()
            if let selectedDay, let section = viewModel.section(for: selectedDay) {
                Text("\(section.items.count) 篇")
                    .font(.caption)
                    .foregroundStyle(AppColors.tertiaryText)
            } else if selectedDay == nil {
                Text("全部")
                    .font(.caption)
                    .foregroundStyle(AppColors.tertiaryText)
            }
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.vertical, 4)
    }

    /// 单天的文章卡片列表。
    private func articleRows(for section: HistoryViewModel.DaySection) -> some View {
        ForEach(section.items) { ranked in
            FeedCardView(
                ranked: ranked,
                sourceTitle: viewModel.sourceTitles[ranked.sourceID] ?? "未知来源",
                isRead: viewModel.readIDs.contains(ranked.id)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                router.path.append(.article(ranked))
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
        }
    }

    private func dayHeader(_ section: HistoryViewModel.DaySection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(section.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.secondaryText)
            Text("\(section.items.count) 篇")
                .font(.caption)
                .foregroundStyle(AppColors.tertiaryText)
            Spacer()
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.top, 4)
    }
}

/// 归档文章的日期分组。
@MainActor
@Observable
final class HistoryViewModel {

    struct DaySection: Identifiable {
        let day: Date?
        let title: String
        let items: [RankedFeedItem]
        var id: String { day.map { String($0.timeIntervalSince1970) } ?? "undated" }
    }

    private(set) var sections: [DaySection] = []
    private(set) var sourceTitles: [UUID: String] = [:]
    private(set) var readIDs: Set<String> = []

    func load(repository: FeedRepository) {
        let data = repository.loadArchiveData(limit: HomeViewModel.timelineLimit)
        sourceTitles = data.sourceTitles
        readIDs = data.readIDs

        let calendar = Calendar.current
        var byDay: [Date: [FeedItem]] = [:]
        var undated: [FeedItem] = []
        for item in data.items {
            if let publishedAt = item.publishedAt {
                byDay[calendar.startOfDay(for: publishedAt), default: []].append(item)
            } else {
                undated.append(item)
            }
        }

        var result: [DaySection] = byDay.keys.sorted(by: >).map { day in
            DaySection(day: day, title: Self.title(for: day), items: byDay[day, default: []].map(ranked))
        }
        if !undated.isEmpty {
            result.append(DaySection(day: nil, title: "日期未知", items: undated.map(ranked)))
        }
        sections = result
    }

    /// 按天取归档（用于日期筛选）。
    func section(for day: Date) -> DaySection? {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        return sections.first { section in
            section.day.map { calendar.isDate($0, inSameDayAs: target) } ?? false
        }
    }

    private func ranked(_ item: FeedItem) -> RankedFeedItem {
        RankedFeedItem(
            item: item,
            sourceID: item.sourceID,
            qualityScore: 0,
            recencyScore: 0,
            score: 0
        )
    }

    private static func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "今天" }
        if calendar.isDateInYesterday(day) { return "昨天" }

        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = sameYear ? "M月d日" : "yyyy年M月d日"
        return formatter.string(from: day)
    }
}

#Preview("历史文章") {
    NavigationStack {
        HistoryView()
    }
    .environment(try! FeedRepository(inMemory: true))
    .environment(AppSettings())
    .environment(AppRouter())
}
