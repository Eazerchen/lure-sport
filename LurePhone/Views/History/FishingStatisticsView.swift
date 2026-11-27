import SwiftUI
import SwiftData

struct FishingStatisticsView: View {
    @Query(filter: #Predicate<FishingSession> { $0.endTime != nil },
           sort: \FishingSession.startTime, order: .reverse)
    private var sessions: [FishingSession]
    @State private var selectedScene = "all"

    private var actual: [FishingSession] { sessions.filter { !$0.isSimulation } }
    private var filtered: [FishingSession] {
        actual.filter { SessionSceneFilter.matches($0, selection: selectedScene) }
    }

    var body: some View {
        let statistics = FishingStatistics(sessions: filtered)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SessionSceneFilter(sessions: actual, selection: $selectedScene)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("每百竿上鱼数").font(.headline).foregroundStyle(LureBrand.mist)
                        Text(fishRateText(statistics.fishPerHundredCasts))
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .foregroundStyle(LureBrand.lime)
                        Text("按有效挥杆场次合计计算")
                            .font(.footnote).foregroundStyle(LureBrand.mist)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LureBrand.deep, in: RoundedRectangle(cornerRadius: 22))
                    VStack(spacing: 16) {
                        LabeledContent("出钓场次", value: "\(statistics.sessionCount) 次")
                        LabeledContent("有效作钓时长", value: fishingDurationText(statistics.totalDuration))
                        LabeledContent("累计挥杆", value: "\(statistics.totalCasts) 竿")
                        LabeledContent("累计上鱼", value: "\(statistics.totalFish) 尾")
                    }
                    .logPanel()
                    if filtered.isEmpty {
                        Text("完成一次实钓后，这里会汇总作钓数据。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if sessions.contains(where: \.isSimulation) {
                        Text("统计汇总实钓记录，模拟记录可在出钓日志中查看。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .background(PhoneLogStyle.background.ignoresSafeArea())
            .navigationTitle("统计")
        }
    }
}
