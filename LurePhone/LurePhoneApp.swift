import SwiftUI
import SwiftData

@main
@MainActor
struct LurePhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 后台投递也会启动 App，不能等界面出现后才激活同步代理。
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
                TabView {
                    SessionHistoryView()
                        .tabItem { Label("出钓记录", systemImage: "clock.arrow.circlepath") }
                    SceneListView(scenes: scenes)
                        .tabItem { Label("场景", systemImage: "list.bullet.rectangle") }
                    FishingStatisticsView()
                        .tabItem { Label("统计", systemImage: "chart.bar") }
                }
                .tint(PhoneLogStyle.accent)
                .modelContainer(container)
                .task { WatchSessionSyncService.shared.setForeground(true) }
                .onChange(of: scenePhase) { _, phase in
                    WatchSessionSyncService.shared.setForeground(phase == .active)
                    if phase == .active {
                        WatchSessionSyncService.shared.start(repository: repository, scenes: scenes)
                    }
                }
            } else {
                ContentUnavailableView(
                    "本地数据暂时无法打开", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("请重新启动 App 后重试。现有数据不会自动清空。\n\(LocalDataController.shared.startupError ?? "")")
                )
            }
        }
    }
}
