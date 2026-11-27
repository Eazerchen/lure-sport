import Foundation
import SwiftData

struct FishingSceneSnapshot: Codable, Equatable {
    let id: UUID?
    let name: String
    let targetFish: [String]
    let remark: String

    static let quickStart = FishingSceneSnapshot(
        id: nil, name: "随手开钓", targetFish: [], remark: ""
    )
}

@Model
final class FishingScene {
    var id: UUID
    var name: String
    var targetFish: [String]
    var remark: String
    var isFavorite: Bool
    @Attribute(originalName: "isDeleted") var isArchived: Bool = false
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(), name: String, targetFish: [String] = [],
        remark: String = "", isFavorite: Bool = false, at date: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.targetFish = targetFish
        self.remark = remark
        self.isFavorite = isFavorite
        self.createdAt = date
        self.updatedAt = date
    }

    var snapshot: FishingSceneSnapshot {
        FishingSceneSnapshot(id: id, name: name, targetFish: targetFish, remark: remark)
    }
}

@Model
final class FishSpecies {
    var id: UUID
    var name: String
    var isCustom: Bool
    @Attribute(originalName: "isDeleted") var isArchived: Bool = false

    init(name: String, isCustom: Bool = true) {
        self.id = UUID()
        self.name = name
        self.isCustom = isCustom
    }
}

@Model
final class SceneCatalogState {
    var key: String = "scene-catalog"
    var catalogID: UUID = UUID()
    var revision: Int = 0
    var acknowledgedRevision: Int = 0
    var hasSeededDefaults: Bool = false

    init() {}
}

struct SceneCatalogDTO: Codable {
    var schemaVersion: Int = 1
    let catalogID: UUID
    let revision: Int
    let scenes: [SceneDefinitionDTO]

    func validate() throws {
        guard schemaVersion == 1, revision >= 0,
              Set(scenes.map(\.id)).count == scenes.count,
              scenes.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw SceneRepositoryError.invalidCatalog
        }
    }
}

struct SceneDefinitionDTO: Codable {
    let id: UUID
    let name: String
    let targetFish: [String]
    let remark: String
    let isFavorite: Bool
    let createdAt: Date
    let updatedAt: Date
}

struct SceneCatalogReceipt: Codable, Equatable {
    let catalogID: UUID
    let revision: Int
}

enum SceneRepositoryError: LocalizedError {
    case emptyName
    case duplicateFish
    case invalidCatalog
    case missingScene

    var errorDescription: String? {
        switch self {
        case .emptyName: return "请填写名称。"
        case .duplicateFish: return "这个鱼种已经存在。"
        case .invalidCatalog: return "场景数据无法读取，请更新两端 App 后重试同步。"
        case .missingScene: return "这个场景已删除，请重新选择。"
        }
    }
}
