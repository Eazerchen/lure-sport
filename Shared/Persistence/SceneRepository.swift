import Foundation
import Combine
import SwiftData

@MainActor
final class SceneRepository: ObservableObject {
    @Published private(set) var scenes: [FishingScene] = []
    @Published private(set) var species: [FishSpecies] = []
    @Published private(set) var revision: Int = 0
    @Published private(set) var acknowledgedRevision: Int = 0
    private(set) var catalogID = UUID()
    private let context: ModelContext

    init(context: ModelContext) throws {
        self.context = context
        context.autosaveEnabled = false
        try reload()
    }

    func seedDefaultsIfNeeded() throws {
        let state = try catalogState()
        guard !state.hasSeededDefaults else { return }
        let presets = [
            ("黑坑-鲈鱼", "鲈鱼"),
            ("黑坑-鳜鱼", "鳜鱼"),
            ("野钓-翘嘴", "翘嘴")
        ]
        for (name, fish) in presets {
            context.insert(FishingScene(name: name, targetFish: [fish]))
        }
        for name in ["鲈鱼", "鳜鱼", "鳟鱼", "翘嘴"] {
            context.insert(FishSpecies(name: name, isCustom: false))
        }
        state.hasSeededDefaults = true
        try saveChange(advanceRevision: true)
    }

    @discardableResult
    func saveScene(
        id: UUID? = nil, name: String, targetFish: [String],
        remark: String, isFavorite: Bool
    ) throws -> FishingScene {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SceneRepositoryError.emptyName }
        let scene: FishingScene
        if let id {
            guard let existing = scenes.first(where: { $0.id == id }) else {
                throw SceneRepositoryError.missingScene
            }
            scene = existing
        } else {
            scene = FishingScene(name: trimmed)
            context.insert(scene)
        }
        scene.name = trimmed
        scene.targetFish = Array(Set(targetFish.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })).sorted()
        scene.remark = remark.trimmingCharacters(in: .whitespacesAndNewlines)
        scene.isFavorite = isFavorite
        scene.updatedAt = Date()
        try saveChange(advanceRevision: true)
        return scene
    }

    func setFavorite(_ scene: FishingScene, to value: Bool) throws {
        scene.isFavorite = value
        scene.updatedAt = Date()
        try saveChange(advanceRevision: true)
    }

    func deleteScene(_ scene: FishingScene) throws {
        scene.isArchived = true
        scene.updatedAt = Date()
        try saveChange(advanceRevision: true)
    }

    func addSpecies(_ name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SceneRepositoryError.emptyName }
        guard !species.contains(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else {
            throw SceneRepositoryError.duplicateFish
        }
        context.insert(FishSpecies(name: trimmed))
        try saveChange(advanceRevision: false)
    }

    func deleteSpecies(_ fish: FishSpecies) throws {
        guard fish.isCustom else { return }
        fish.isArchived = true
        try saveChange(advanceRevision: false)
    }

    func catalog() throws -> SceneCatalogDTO {
        let state = try catalogState()
        return SceneCatalogDTO(
            catalogID: state.catalogID, revision: state.revision,
            scenes: scenes.map {
                SceneDefinitionDTO(
                    id: $0.id, name: $0.name, targetFish: $0.targetFish, remark: $0.remark,
                    isFavorite: $0.isFavorite, createdAt: $0.createdAt, updatedAt: $0.updatedAt
                )
            }
        )
    }

    func applyCatalog(_ dto: SceneCatalogDTO) throws {
        try dto.validate()
        let state = try catalogState()
        if dto.catalogID == state.catalogID, dto.revision <= state.revision { return }
        let stored = try context.fetch(FetchDescriptor<FishingScene>())
        let incomingIDs = Set(dto.scenes.map(\.id))
        for scene in stored where !incomingIDs.contains(scene.id) {
            scene.isArchived = true
        }
        for item in dto.scenes {
            let scene: FishingScene
            if let existing = stored.first(where: { $0.id == item.id }) {
                scene = existing
            } else {
                scene = FishingScene(id: item.id, name: item.name)
                context.insert(scene)
            }
            scene.name = item.name
            scene.targetFish = item.targetFish
            scene.remark = item.remark
            scene.isFavorite = item.isFavorite
            scene.isArchived = false
            scene.createdAt = item.createdAt
            scene.updatedAt = item.updatedAt
        }
        state.catalogID = dto.catalogID
        state.revision = dto.revision
        state.acknowledgedRevision = dto.revision
        try saveChange(advanceRevision: false)
    }

    func acknowledge(_ receipt: SceneCatalogReceipt) throws {
        let state = try catalogState()
        guard receipt.catalogID == state.catalogID,
              receipt.revision <= state.revision,
              receipt.revision > state.acknowledgedRevision else { return }
        state.acknowledgedRevision = receipt.revision
        try saveChange(advanceRevision: false)
    }

    private func catalogState() throws -> SceneCatalogState {
        if let state = try context.fetch(FetchDescriptor<SceneCatalogState>()).first { return state }
        let state = SceneCatalogState()
        context.insert(state)
        return state
    }

    private func saveChange(advanceRevision: Bool) throws {
        do {
            if advanceRevision {
                let state = try catalogState()
                state.revision += 1
            }
            try context.save()
            try reload()
        } catch {
            // 此上下文仅管理场景，不回滚正在作钓或手机日志的上下文。
            context.rollback()
            try? reload()
            throw error
        }
    }

    private func reload() throws {
        let state = try catalogState()
        scenes = try context.fetch(FetchDescriptor<FishingScene>())
            .filter { !$0.isArchived }
            .sorted {
                if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
                return $0.createdAt < $1.createdAt
            }
        species = try context.fetch(FetchDescriptor<FishSpecies>())
            .filter { !$0.isArchived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        catalogID = state.catalogID
        revision = state.revision
        acknowledgedRevision = state.acknowledgedRevision
    }
}
