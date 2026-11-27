import SwiftUI
import SwiftData

struct SessionHistoryView: View {
    @Query(filter: #Predicate<FishingSession> { $0.endTime != nil },
           sort: \FishingSession.startTime, order: .reverse)
    private var sessions: [FishingSession]
    @ObservedObject private var sync = WatchSessionSyncService.shared
    @State private var selectedScene = "all"

    private var filteredSessions: [FishingSession] {
        sessions.filter { SessionSceneFilter.matches($0, selection: selectedScene) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    masthead
                    overview
                    syncStatus
                    SessionSceneFilter(sessions: sessions, selection: $selectedScene)
                    history
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .background(PhoneLogStyle.background.ignoresSafeArea())
            .navigationTitle("出钓记录")
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { sync.refresh() }
        }
    }

    private var masthead: some View {
        HStack(spacing: 10) {
            LureBrandMark()
                .padding(5)
                .frame(width: 42, height: 42)
                .background(LureBrand.deep, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text("挥杆破空").font(.headline)
                Text("LURE SPORT")
                    .font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Spacer()
            Button {
                sync.refresh()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(PhoneLogStyle.paper, in: Circle())
            }
            .accessibilityLabel("重试同步")
        }
    }

    private var overview: some View {
        let actual = filteredSessions.filter { !$0.isSimulation }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("FIELD LOG")
                    .font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(LureBrand.lime)
                    .accessibilityHidden(true)
                Text("出钓记录")
                    .font(.system(.largeTitle, weight: .heavy))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
            }
            Rectangle()
                .fill(LureBrand.mist.opacity(0.28))
                .frame(height: 1)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { totals(actual) }
                VStack(alignment: .leading, spacing: 10) { totals(actual) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            LureBrand.deep.overlay { LogWaterlines() }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    @ViewBuilder
    private func totals(_ actual: [FishingSession]) -> some View {
        LogMetric(label: "实钓场次", value: "\(actual.count)", onDark: true)
        LogMetric(label: "累计挥杆", value: "\(FishingStatistics(sessions: actual).totalCasts)", onDark: true)
        LogMetric(label: "累计上鱼", value: "\(FishingStatistics(sessions: actual).totalFish)", onDark: true)
    }

    private var syncStatus: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(sync.statusText, systemImage: "applewatch")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let error = sync.lastError {
                Text(error).font(.footnote).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 3)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近出钓").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(filteredSessions.count) 条").font(.subheadline).foregroundStyle(.secondary)
            }
            if filteredSessions.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("还没有出钓记录").font(.headline)
                    Text("在 Apple Watch 上结束并保存出钓后，记录会同步到这里。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .logPanel()
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filteredSessions) { session in
                        NavigationLink {
                            SessionDetailView(session: session)
                        } label: {
                            sessionRow(session)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func sessionRow(_ session: FishingSession) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(session.effectiveScene.name).font(.headline)
                Text("\(session.effectiveCastsCount) 竿  ·  \(session.effectiveFishCount) 尾上鱼")
                    .font(.subheadline)
                    .foregroundStyle(PhoneLogStyle.accent)
                Text("\(fishingDurationText(session.durationSeconds))  ·  每百竿 \(fishRateText(session.fishPerHundredCasts)) 尾")
                    .font(.caption).foregroundStyle(.secondary)
                if session.isSimulation {
                    Text("模拟记录").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .logPanel()
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct SessionDetailView: View {
    @Bindable var session: FishingSession
    @State private var showingEditor = false

    private var visibleEvents: [FishingEvent] {
        session.events.filter { $0.eventType != .bite }.sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(session.effectiveScene.name)
                        .font(.system(.title, weight: .heavy))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text(session.isSimulation ? "模拟记录" : session.startTime.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(LureBrand.mist)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 10) { metrics }
                        VStack(alignment: .leading, spacing: 10) { metrics }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { LureBrand.deep.overlay { LogWaterlines() } }
                .clipShape(RoundedRectangle(cornerRadius: 22))

                VStack(alignment: .leading, spacing: 12) {
                    Text("场景与备注").font(.headline).accessibilityAddTraits(.isHeader)
                    LabeledContent("目标鱼种", value: session.effectiveScene.targetFish.isEmpty
                                   ? "未指定" : session.effectiveScene.targetFish.joined(separator: "、"))
                    if !session.effectiveScene.remark.isEmpty {
                        Text(session.effectiveScene.remark).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(session.sessionNote.isEmpty ? "暂未添加日志备注" : session.sessionNote)
                        .font(.subheadline).foregroundStyle(.secondary)
                    LabeledContent("每百竿上鱼数", value: fishRateText(session.fishPerHundredCasts))
                }
                .logPanel()

                VStack(alignment: .leading, spacing: 12) {
                    Text("作钓时间").font(.headline).accessibilityAddTraits(.isHeader)
                    LabeledContent("开始", value: session.startTime.formatted(date: .abbreviated, time: .shortened))
                    if let end = session.endTime {
                        LabeledContent("结束", value: end.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .logPanel()

                VStack(alignment: .leading, spacing: 12) {
                    Text("运动数据").font(.headline).accessibilityAddTraits(.isHeader)
                    LabeledContent("平均心率", value: session.hasHeartRateData ? "\(Int(session.averageHeartRateBpm)) bpm" : "未记录")
                    LabeledContent("最高心率", value: session.hasHeartRateData ? "\(Int(session.maxHeartRateBpm)) bpm" : "未记录")
                    LabeledContent("活动热量", value: session.hasEnergyData ? "\(Int(session.activeCaloriesKcal)) kcal" : "未记录")
                    LabeledContent("抛投峰值", value: session.maxCastGForce > 0
                                   ? String(format: "%.1f G", session.maxCastGForce) : "未记录")
                }
                .logPanel()

                VStack(alignment: .leading, spacing: 12) {
                    Text("事件时间线").font(.headline).accessibilityAddTraits(.isHeader)
                    if visibleEvents.isEmpty {
                        Text("本次没有标记事件").foregroundStyle(.secondary)
                    }
                    ForEach(visibleEvents) { event in
                        HStack {
                            Label(event.eventType == .catchFish ? "中鱼" : event.eventType.rawValue,
                                  systemImage: event.eventType == .catchFish ? "fish" : "mappin")
                            Spacer()
                            Text(event.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .logPanel()
                DisclosureGroup("手表原始记录") {
                    VStack(spacing: 12) {
                        LabeledContent("开钓场景", value: session.originalScene?.name ?? session.title)
                        LabeledContent("原始挥杆", value: "\(session.totalCastsCount) 竿")
                        LabeledContent("原始上鱼", value: "\(session.totalCatches) 尾")
                    }
                    .font(.subheadline).padding(.top, 8)
                }
                .logPanel()
            }
            .padding(20)
        }
        .background(PhoneLogStyle.background.ignoresSafeArea())
        .navigationTitle("出钓详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { Button("编辑") { showingEditor = true } }
        .sheet(isPresented: $showingEditor) {
            if let scenes = LocalDataController.shared.scenes {
                SessionEditorView(session: session, scenes: scenes)
            }
        }
    }

    @ViewBuilder
    private var metrics: some View {
        let seconds = Int(session.durationSeconds)
        LogMetric(label: "挥杆 · 次", value: "\(session.effectiveCastsCount)", onDark: true)
        LogMetric(label: "上鱼 · 尾", value: "\(session.effectiveFishCount)", onDark: true)
        LogMetric(label: "时长", value: "\(seconds / 60)分\(seconds % 60)秒", onDark: true)
    }
}
