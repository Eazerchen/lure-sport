import Foundation
import SwiftData

@MainActor
final class LocalDataController {
    static let shared = LocalDataController()

    let container: ModelContainer?
    let repository: SessionRepository?
    let scenes: SceneRepository?
    let startupError: String?

    init() {
        do {
            let schema = Schema([
                Rod.self, Reel.self, FishingLine.self, Lure.self, TackleCombo.self,
                FishingSession.self, FishingEvent.self,
                FishingScene.self, FishSpecies.self, SceneCatalogState.self
            ])
            // 沿用默认数据库路径，保留已经录入的装备；显式关闭 CloudKit。
            let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            var directory = configuration.url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // 数据库包含个人健康数据，不进入 App 的 iCloud 备份。
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let scenes = try SceneRepository(context: ModelContext(container))
            #if os(iOS)
            try scenes.seedDefaultsIfNeeded()
            #endif
            self.container = container
            self.repository = SessionRepository(context: container.mainContext)
            self.scenes = scenes
            self.startupError = nil
        } catch {
            self.container = nil
            self.repository = nil
            self.scenes = nil
            self.startupError = error.localizedDescription
        }
    }
}
