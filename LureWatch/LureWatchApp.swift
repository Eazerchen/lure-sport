import SwiftUI
import SwiftData

@main
@MainActor
struct LureWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        if let repository = LocalDataController.shared.repository,
           let scenes = LocalDataController.shared.scenes {
            WatchSessionSyncService.shared.start(repository: repository, scenes: scenes)
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container = LocalDataController.shared.container,
               let repository = LocalDataController.shared.repository,
               let scenes = LocalDataController.shared.scenes {
                WatchStartSessionView(scenes: scenes)
                    .tint(LureBrand.lime)
                    .modelContainer(container)
                    .task { WatchSessionSyncService.shared.setForeground(true) }
                    .onChange(of: scenePhase) { _, phase in
                        WatchSessionSyncService.shared.setForeground(phase == .active)
                        if phase == .active {
                            WatchSessionSyncService.shared.start(repository: repository, scenes: scenes)
                            FishingWorkoutManager.shared.loadInterruptedSession()
                        } else {
                            FishingWorkoutManager.shared.checkpoint()
                        }
                    }
            } else {
                ScrollView {
                    Text("本地数据暂时无法打开，请重新启动 App 后重试。现有数据不会自动清空。")
                        .font(.footnote).padding()
                }
            }
        }
        .backgroundTask(.watchConnectivity) {
            await MainActor.run { WatchSessionSyncService.shared.refresh() }
        }
    }
}
