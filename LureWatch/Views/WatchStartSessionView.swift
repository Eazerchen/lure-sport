import SwiftUI
import SwiftData

struct WatchStartSessionView: View {
    @ObservedObject private var workoutManager = FishingWorkoutManager.shared
    @ObservedObject private var sync = WatchSessionSyncService.shared
    @ObservedObject var scenes: SceneRepository
    @AppStorage("lastFishingSceneID") private var selectedSceneID = ""
    @AppStorage("hasSeenCastingWearHint") private var hasSeenWearHint = false
    @Query(filter: #Predicate<FishingSession> { $0.endTime != nil },
           sort: \FishingSession.startTime, order: .reverse)
    private var sessions: [FishingSession]
    @State private var isStarting = false
    @State private var startError: String?
    @State private var showingWearHint = false

    var body: some View {
        if workoutManager.isActive {
            WatchActiveSessionView()
        } else {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            LureBrandMark()
                                .padding(3)
                                .frame(width: 41, height: 41)
                                .background(LureBrand.deep, in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("挥杆破空").font(.headline)
                                Text("LURE SPORT")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .tracking(1.6)
                                    .foregroundStyle(LureBrand.mist)
                                    .accessibilityHidden(true)
                            }
                        }

                        if let interrupted = workoutManager.recoveredSession {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("有一条未结束的记录").font(.footnote.bold())
                                Text("已记录至 \(interrupted.lastUpdatedAt.formatted(date: .omitted, time: .shortened))，按此时间结束。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Button("保存已记录部分") { workoutManager.saveInterruptedSession() }
                                .buttonStyle(WatchFieldButtonStyle())
                        } else {
                            NavigationLink {
                                WatchSceneSelectionView(scenes: scenes, selectedID: $selectedSceneID)
                            } label: {
                                HStack {
                                    Text(selectedScene?.name ?? "随手开钓").lineLimit(1)
                                    Spacer(minLength: 2)
                                    Image(systemName: "chevron.down").font(.caption2)
                                }
                                .font(.footnote)
                                .frame(minHeight: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("选择场景，当前\(selectedScene?.name ?? "随手开钓")")
                            Button {
                                if hasSeenWearHint { beginSession() }
                                else { showingWearHint = true }
                            } label: {
                                if isStarting || workoutManager.isFinishing {
                                    ProgressView().tint(LureBrand.deep)
                                } else {
                                    Label("开始出钓", systemImage: "play.fill")
                                }
                            }
                            .buttonStyle(WatchFieldButtonStyle())
                            .disabled(isStarting || workoutManager.isFinishing)
                        }

                        if let error = workoutManager.storageError {
                            Text(error).font(.caption2).foregroundStyle(.red)
                        }
                        if let notice = workoutManager.healthNotice {
                            Text(notice).font(.caption2).foregroundStyle(.orange)
                        }

                        if !sessions.isEmpty {
                            Text("最近出钓")
                                .font(.footnote.bold())
                                .accessibilityAddTraits(.isHeader)
                            ForEach(sessions.prefix(5)) { session in
                                NavigationLink {
                                    WatchSavedSessionView(session: session)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(session.effectiveScene.name).font(.caption.bold()).lineLimit(1)
                                        Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption.weight(.semibold))
                                        Text("\(session.totalCastsCount) 次抛投 · \(session.totalCatches) 尾中鱼")
                                            .font(.caption2)
                                            .foregroundStyle(LureBrand.mist)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .padding(.horizontal, 9)
                                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Label(sync.statusText, systemImage: "iphone")
                                .foregroundStyle(LureBrand.mist)
                            if let error = sync.lastError {
                                Text(error).foregroundStyle(.orange)
                            }
                            Button("重试同步") { sync.refresh() }
                                .font(.footnote)
                        }
                        .font(.caption2)
                        Text(sync.sceneStatusText).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 7)
                }
                .background(Color.black.ignoresSafeArea())
                .onChange(of: scenes.revision) { _, _ in reconcileSceneSelection() }
                .onChange(of: workoutManager.isActive) { _, active in
                    if !active { reconcileSceneSelection() }
                }
                .confirmationDialog("挥杆识别", isPresented: $showingWearHint, titleVisibility: .visible) {
                    Button("开始出钓") {
                        hasSeenWearHint = true
                        beginSession()
                    }
                    Button("稍后", role: .cancel) {}
                } message: {
                    Text("戴在持竿手更有助于记录挥杆，轻抛等动作可在作钓操作中手动修正。")
                }
                .alert("无法开始出钓", isPresented: Binding(
                    get: { startError != nil },
                    set: { if !$0 { startError = nil } }
                )) {
                    Button("好", role: .cancel) { startError = nil }
                } message: {
                    Text(startError ?? "请稍后重试。")
                }
            }
        }
    }

    private var selectedScene: FishingScene? {
        scenes.scenes.first { $0.id.uuidString == selectedSceneID }
    }

    private func beginSession() {
        isStarting = true
        Task { @MainActor in
            defer { isStarting = false }
            do {
                try await workoutManager.startSession(scene: selectedScene?.snapshot ?? .quickStart)
            } catch {
                startError = error.localizedDescription
                workoutManager.loadInterruptedSession()
            }
        }
    }

    private func reconcileSceneSelection() {
        if !workoutManager.isActive, selectedScene == nil { selectedSceneID = "" }
    }
}

private struct WatchSceneSelectionView: View {
    @ObservedObject var scenes: SceneRepository
    @Binding var selectedID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button("随手开钓") {
                selectedID = ""
                dismiss()
            }
            ForEach(scenes.scenes) { scene in
                Button {
                    selectedID = scene.id.uuidString
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(scene.name)
                            if scene.isFavorite { Image(systemName: "star.fill") }
                            if selectedID == scene.id.uuidString { Image(systemName: "checkmark") }
                        }
                        if !scene.targetFish.isEmpty {
                            Text(scene.targetFish.joined(separator: "、"))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("选择场景")
    }
}

private struct WatchSavedSessionView: View {
    @Bindable var session: FishingSession

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.effectiveScene.name).font(.headline)
                Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote.weight(.semibold))
                if session.isSimulation {
                    Text("模拟记录").font(.caption2).foregroundStyle(LureBrand.mist)
                }
            }
            LabeledContent("时长", value: "\(Int(session.durationSeconds / 60))分\(Int(session.durationSeconds) % 60)秒")
            LabeledContent("抛投", value: "\(session.totalCastsCount)次")
            LabeledContent("中鱼", value: "\(session.totalCatches)尾")
            Label(session.syncDescription,
                  systemImage: session.syncState == "synced" ? "checkmark.circle" : "iphone")
                .font(.caption2)
                .foregroundStyle(LureBrand.mist)
            if session.syncState == "failed" {
                Button("重试同步") { WatchSessionSyncService.shared.refresh() }
            }
        }
        .navigationTitle("出钓记录")
    }
}
