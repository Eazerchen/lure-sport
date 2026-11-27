import XCTest
import SwiftData
@testable import LurePhone

final class V1ProductTests: XCTestCase {
    @MainActor
    private func database(url: URL? = nil, allowsSave: Bool = true) throws -> ModelContainer {
        let schema = Schema([
            Rod.self, Reel.self, FishingLine.self, Lure.self, TackleCombo.self,
            FishingSession.self, FishingEvent.self, FishingScene.self, FishSpecies.self,
            SceneCatalogState.self
        ])
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, allowsSave: allowsSave, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(for: schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = false
        return container
    }

    @MainActor
    private func sceneRepository(_ container: ModelContainer) throws -> SceneRepository {
        try SceneRepository(context: ModelContext(container))
    }

    @MainActor
    func testPresetsAreSeededOnceAndDeletedPresetStaysDeleted() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        try scenes.seedDefaultsIfNeeded()
        XCTAssertEqual(Set(scenes.scenes.map(\.name)), ["黑坑-鲈鱼", "黑坑-鳜鱼", "野钓-翘嘴"])
        XCTAssertEqual(scenes.species.count, 4)
        let deletedID = scenes.scenes[0].id
        try scenes.deleteScene(scenes.scenes[0])
        let reopened = try sceneRepository(container)
        try reopened.seedDefaultsIfNeeded()
        XCTAssertEqual(reopened.scenes.count, 2)
        XCTAssertFalse(reopened.scenes.contains { $0.id == deletedID })
        XCTAssertEqual(reopened.species.count, 4)
    }

    @MainActor
    func testSceneEditingFavoritesAndCustomFishValidation() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        try scenes.seedDefaultsIfNeeded()
        XCTAssertThrowsError(try scenes.saveScene(name: "  ", targetFish: [], remark: "", isFavorite: false))
        try scenes.addSpecies("  马口  ")
        XCTAssertTrue(scenes.species.contains { $0.name == "马口" })
        XCTAssertThrowsError(try scenes.addSpecies("马口"))
        let scene = try scenes.saveScene(
            name: " 溪流 ", targetFish: ["马口", "鳟鱼"], remark: " 上游 ", isFavorite: true
        )
        XCTAssertEqual(scenes.scenes.first?.id, scene.id)
        XCTAssertEqual(scene.name, "溪流")
        XCTAssertEqual(scene.remark, "上游")
        let oldRevision = scenes.revision
        try scenes.saveScene(id: scene.id, name: "溪流早场", targetFish: ["马口"], remark: "", isFavorite: false)
        XCTAssertGreaterThan(scenes.revision, oldRevision)
        XCTAssertEqual(scenes.scenes.first { $0.id == scene.id }?.name, "溪流早场")
    }

    @MainActor
    func testSavingDeletedSceneCannotCreateAnUnexpectedReplacement() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        let scene = try scenes.saveScene(name: "QA 场景", targetFish: [], remark: "", isFavorite: false)
        let id = scene.id
        try scenes.deleteScene(scene)
        let revision = scenes.revision
        XCTAssertThrowsError(try scenes.saveScene(id: id, name: "旧编辑页面", targetFish: [], remark: "", isFavorite: false))
        XCTAssertTrue(scenes.scenes.isEmpty)
        XCTAssertEqual(scenes.revision, revision)
    }

    @MainActor
    func testSceneParametersTrimAndDeduplicateFishNames() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        XCTAssertThrowsError(try scenes.addSpecies(" \n "))
        try scenes.addSpecies("QA-FISH")
        XCTAssertThrowsError(try scenes.addSpecies("qa-fish"))
        let scene = try scenes.saveScene(name: "  QA 场景  ", targetFish: ["鲈鱼", " 鲈鱼 ", " ", "鳜鱼"], remark: "  备注  ", isFavorite: true)
        XCTAssertEqual(scene.name, "QA 场景")
        XCTAssertEqual(Set(scene.targetFish), ["鲈鱼", "鳜鱼"])
        XCTAssertEqual(scene.remark, "备注")
    }

    @MainActor
    func testSceneFilterResetsAfterLastMatchingRecordChangesCategory() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let original = FishingSceneSnapshot(id: UUID(), name: "原场景", targetFish: [], remark: "")
        let session = try repository.startSession(isSimulation: true, scene: original)
        try repository.finish(session)
        let selected = try XCTUnwrap(original.id).uuidString
        XCTAssertEqual(SessionSceneFilter.validSelection(selected, sessions: [session]), selected)
        try repository.savePhoneEdits(session, sceneOverride: .quickStart, note: "", casts: 0, fish: 0)
        XCTAssertEqual(SessionSceneFilter.validSelection(selected, sessions: [session]), "all")
        XCTAssertEqual(SessionSceneFilter.validSelection("quick", sessions: []), "quick")
        XCTAssertTrue(SessionSceneFilter.matches(session, selection: "quick"))
    }

    @MainActor
    func testEditingOnlyNoteRetainsCategorySnapshotUntilExplicitlyReselected() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        let repository = SessionRepository(context: container.mainContext)
        let session = try repository.startSession(isSimulation: true)
        try repository.finish(session)
        let scene = try scenes.saveScene(name: "早场", targetFish: ["鲈鱼"], remark: "旧备注", isFavorite: false)
        let snapshot = scene.snapshot
        try repository.savePhoneEdits(session, sceneOverride: snapshot, note: "", casts: 0, fish: 0)
        try scenes.saveScene(id: scene.id, name: "晚场", targetFish: ["鳜鱼"], remark: "新备注", isFavorite: false)
        let selection = SessionSceneSelection(session: session)
        try repository.savePhoneEdits(session, sceneOverride: selection.snapshot(for: session, scenes: scenes.scenes),
                                     note: "仅修改日志备注", casts: 0, fish: 0)
        XCTAssertEqual(session.effectiveScene, snapshot)
        let explicit = SessionSceneSelection.scene(scene.id)
        XCTAssertEqual(try explicit.snapshot(for: session, scenes: scenes.scenes)?.name, "晚场")
        XCTAssertNil(try SessionSceneSelection.original.snapshot(for: session, scenes: scenes.scenes))
        try scenes.deleteScene(scene)
        XCTAssertEqual(try selection.snapshot(for: session, scenes: scenes.scenes), snapshot)
        XCTAssertThrowsError(try explicit.snapshot(for: session, scenes: scenes.scenes))
    }

    @MainActor
    func testInvalidCountsDoNotChangeStoredRecordAndLargeCountsRemainUsable() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let session = try repository.startSession(isSimulation: true)
        try repository.finish(session)
        XCTAssertThrowsError(try repository.savePhoneEdits(session, sceneOverride: .quickStart, note: "无效输入", casts: -1, fish: 1))
        XCTAssertThrowsError(try repository.savePhoneEdits(session, sceneOverride: .quickStart, note: "无效输入", casts: 1, fish: -1))
        XCTAssertEqual(session.sessionNote, "")
        XCTAssertEqual(session.effectiveCastsCount, 0)
        XCTAssertEqual(session.effectiveFishCount, 0)
        try repository.savePhoneEdits(session, sceneOverride: nil, note: " 边界计数 ", casts: Int.max, fish: Int.max)
        XCTAssertEqual(session.fishPerHundredCasts, 100)
        XCTAssertEqual(session.sessionNote, "边界计数")
        let totals = FishingStatistics(sessions: [session, session])
        XCTAssertEqual(totals.totalCasts, Decimal(Int.max) * 2)
        XCTAssertEqual(totals.fishPerHundredCasts, 100)
    }

    @MainActor
    func testSceneDeletionAndOldCatalogDoNotChangeActiveRecordSnapshot() throws {
        let phoneDatabase = try database()
        let phoneScenes = try sceneRepository(phoneDatabase)
        try phoneScenes.seedDefaultsIfNeeded()
        let firstCatalog = try phoneScenes.catalog()
        let watchDatabase = try database()
        let watchScenes = try sceneRepository(watchDatabase)
        try watchScenes.applyCatalog(firstCatalog)
        let selected = try XCTUnwrap(watchScenes.scenes.first)
        let original = selected.snapshot
        let watch = SessionRepository(context: watchDatabase.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try watch.startSession(isSimulation: true, scene: original, at: start)

        let phoneScene = try XCTUnwrap(phoneScenes.scenes.first { $0.id == selected.id })
        try phoneScenes.deleteScene(phoneScene)
        let updatedCatalog = try phoneScenes.catalog()
        try watchScenes.applyCatalog(updatedCatalog)
        try watchScenes.applyCatalog(firstCatalog)
        XCTAssertFalse(watchScenes.scenes.contains { $0.id == original.id })
        XCTAssertEqual(watchScenes.revision, updatedCatalog.revision)
        XCTAssertEqual(session.originalScene, original)
        try watch.finish(session, at: start.addingTimeInterval(60))
        let dto = try watch.snapshot(session)
        XCTAssertEqual(dto.scene, original)
        let receiver = SessionRepository(context: phoneDatabase.mainContext)
        try receiver.importSession(dto)
        XCTAssertEqual(try receiver.session(id: session.id)?.originalScene, original)
    }

    @MainActor
    func testFreshPhoneCatalogCanReplaceAnOlderInstall() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        let id = UUID()
        try scenes.applyCatalog(SceneCatalogDTO(catalogID: id, revision: 50, scenes: []))
        let newID = UUID()
        try scenes.applyCatalog(SceneCatalogDTO(catalogID: newID, revision: 1, scenes: []))
        XCTAssertEqual(scenes.catalogID, newID)
        XCTAssertEqual(scenes.revision, 1)
    }

    @MainActor
    func testOlderReceiptDoesNotConfirmNewSceneChanges() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        try scenes.seedDefaultsIfNeeded()
        let old = try scenes.catalog()
        try scenes.saveScene(name: "新钓场", targetFish: [], remark: "", isFavorite: false)
        try scenes.acknowledge(SceneCatalogReceipt(catalogID: old.catalogID, revision: old.revision))
        XCTAssertLessThan(scenes.acknowledgedRevision, scenes.revision)
        try scenes.acknowledge(SceneCatalogReceipt(catalogID: scenes.catalogID, revision: scenes.revision))
        XCTAssertEqual(scenes.acknowledgedRevision, scenes.revision)
    }

    @MainActor
    func testPauseExcludesTimeAndDisablesBothCounters() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        try repository.recordCatch(session, at: start.addingTimeInterval(10))
        try repository.adjustCasts(session, by: 1, at: start.addingTimeInterval(20))
        try repository.pause(session, at: start.addingTimeInterval(40))
        try repository.recordCatch(session, at: start.addingTimeInterval(50))
        try repository.adjustCasts(session, by: 1, at: start.addingTimeInterval(60))
        XCTAssertFalse(try repository.undoLatestCatch(session, at: start.addingTimeInterval(70)))
        XCTAssertEqual(session.totalCatches, 1)
        XCTAssertEqual(session.totalCastsCount, 1)
        XCTAssertEqual(session.activeDuration(at: start.addingTimeInterval(90)), 40)
        try repository.resume(session, at: start.addingTimeInterval(100))
        try repository.finish(session, at: start.addingTimeInterval(130))
        XCTAssertEqual(session.durationSeconds, 70)
        XCTAssertEqual(try repository.snapshot(session).activeDurationSeconds, 70)
    }

    @MainActor
    func testRecoveryWhilePausedKeepsOnlyTheSavedActiveTime() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        try repository.pause(session, at: start.addingTimeInterval(20))
        try repository.checkpoint(session, at: start.addingTimeInterval(80))
        try repository.finish(session, at: session.lastUpdatedAt)
        XCTAssertEqual(session.durationSeconds, 20)
        XCTAssertEqual(session.endTime, start.addingTimeInterval(80))
    }

    @MainActor
    func testFailedPauseRestoresTheRunningClock() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("clock.store")
        let writable = try database(url: url)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = try SessionRepository(context: writable.mainContext).startSession(isSimulation: true, at: start)
        let readOnly = try database(url: url, allowsSave: false)
        let repository = SessionRepository(context: readOnly.mainContext)
        let session = try XCTUnwrap(repository.session(id: original.id))
        XCTAssertThrowsError(try repository.pause(session, at: start.addingTimeInterval(30)))
        XCTAssertFalse(session.isPaused)
        XCTAssertEqual(session.activeDuration(at: start.addingTimeInterval(40)), 40)
        XCTAssertEqual(session.lastUpdatedAt, start)
    }

    @MainActor
    func testCatchUndoDeletesOnlyTheMostRecentFishAndNeverGoesNegative() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        try repository.recordCatch(session, at: start.addingTimeInterval(10))
        let firstID = try XCTUnwrap(session.events.first?.id)
        try repository.recordCatch(session, at: start.addingTimeInterval(20))
        XCTAssertTrue(try repository.undoLatestCatch(session, at: start.addingTimeInterval(30)))
        XCTAssertEqual(session.events.map(\.id), [firstID])
        XCTAssertTrue(try repository.undoLatestCatch(session, at: start.addingTimeInterval(40)))
        XCTAssertFalse(try repository.undoLatestCatch(session, at: start.addingTimeInterval(50)))
        try repository.adjustCasts(session, by: -1, at: start.addingTimeInterval(60))
        XCTAssertEqual(session.totalCatches, 0)
        XCTAssertEqual(session.totalCastsCount, 0)
    }

    @MainActor
    func testPhoneCorrectionsSurviveDuplicateDeliveryAndKeepRawData() throws {
        let sourceDatabase = try database()
        let source = SessionRepository(context: sourceDatabase.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let originalScene = FishingSceneSnapshot(id: UUID(), name: "野钓-翘嘴", targetFish: ["翘嘴"], remark: "")
        let session = try source.startSession(isSimulation: true, scene: originalScene, at: start)
        session.totalCastsCount = 120
        try source.recordCatch(session, at: start.addingTimeInterval(20))
        try source.finish(session, at: start.addingTimeInterval(60))
        let dto = try source.snapshot(session)
        let destinationDatabase = try database()
        let destination = SessionRepository(context: destinationDatabase.mainContext)
        try destination.importSession(dto)
        let received = try XCTUnwrap(destination.session(id: dto.sessionId))
        let override = FishingSceneSnapshot(id: UUID(), name: "溪流", targetFish: ["马口"], remark: "")
        try destination.savePhoneEdits(received, sceneOverride: override, note: "早口较好", casts: 100, fish: 3)
        try destination.importSession(dto)
        XCTAssertEqual(received.effectiveScene, override)
        XCTAssertEqual(received.sessionNote, "早口较好")
        XCTAssertEqual(received.effectiveCastsCount, 100)
        XCTAssertEqual(received.effectiveFishCount, 3)
        XCTAssertEqual(received.totalCastsCount, 120)
        XCTAssertEqual(received.totalCatches, 1)
        XCTAssertEqual(received.fishPerHundredCasts, 3)
        XCTAssertEqual(try destination.snapshot(received).scene, originalScene)
        XCTAssertThrowsError(try destination.savePhoneEdits(received, sceneOverride: nil, note: "", casts: -1, fish: 0))
        XCTAssertEqual(received.effectiveCastsCount, 100)
    }

    @MainActor
    func testStatisticsWeightByCastsAndKeepZeroCastFishOutsideTheRate() throws {
        let one = FishingSession(totalCastsCount: 10)
        one.correctedFishCount = 1
        let two = FishingSession(totalCastsCount: 100)
        two.correctedFishCount = 1
        let zero = FishingSession(totalCastsCount: 0)
        zero.correctedFishCount = 5
        let stats = FishingStatistics(sessions: [one, two, zero])
        XCTAssertEqual(stats.sessionCount, 3)
        XCTAssertEqual(stats.totalFish, 7)
        XCTAssertEqual(stats.totalCasts, 110)
        XCTAssertEqual(try XCTUnwrap(stats.fishPerHundredCasts), 2.0 / 110 * 100, accuracy: 0.0001)
        XCTAssertNil(zero.fishPerHundredCasts)
        two.correctedFishCount = 0
        XCTAssertEqual(two.fishPerHundredCasts, 0)
    }

    @MainActor
    func testLegacyPayloadWithoutSceneOrActiveTimeStillImports() throws {
        let sourceDatabase = try database()
        let source = SessionRepository(context: sourceDatabase.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try source.startSession(isSimulation: true, at: start)
        try source.finish(session, at: start.addingTimeInterval(60))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(source.snapshot(session))) as? [String: Any])
        object["schemaVersion"] = 1
        object.removeValue(forKey: "scene")
        object.removeValue(forKey: "activeDurationSeconds")
        let legacy = try JSONDecoder().decode(SessionSyncDTO.self, from: JSONSerialization.data(withJSONObject: object))
        let destinationDatabase = try database()
        let destination = SessionRepository(context: destinationDatabase.mainContext)
        try destination.importSession(legacy)
        let restored = try XCTUnwrap(destination.session(id: session.id))
        XCTAssertEqual(restored.durationSeconds, 60)
        XCTAssertNil(restored.originalScene)
        XCTAssertEqual(restored.effectiveCastsCount, session.totalCastsCount)
    }

    @MainActor
    func testCatalogReceiptWaitsForSuccessfulSaveAndSurvivesReopen() throws {
        let container = try database()
        let scenes = try sceneRepository(container)
        try scenes.seedDefaultsIfNeeded()
        let dto = try scenes.catalog()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = SessionTransferFiles(root: root)
        try files.stageIncomingCatalog(JSONEncoder().encode(dto))
        enum SaveFailure: Error { case unavailable }
        XCTAssertFalse(try files.processCatalogInbox { _ in throw SaveFailure.unavailable }.isEmpty)
        XCTAssertNil(try files.pendingCatalogReceipt())
        let reopened = SessionTransferFiles(root: root)
        XCTAssertTrue(try reopened.processCatalogInbox { _ in }.isEmpty)
        XCTAssertEqual(try reopened.pendingCatalogReceipt(), SceneCatalogReceipt(catalogID: dto.catalogID, revision: dto.revision))
        let stale = SceneCatalogReceipt(catalogID: dto.catalogID, revision: 0)
        try reopened.removeCatalogReceipt(ifMatching: stale)
        XCTAssertNotNil(try reopened.pendingCatalogReceipt())
    }

    @MainActor
    func testIncomingRecordReceiptIsDurableAndFailureStaysRetryable() throws {
        let container = try database()
        let repository = SessionRepository(context: container.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        try repository.finish(session, at: start.addingTimeInterval(60))
        try repository.markTransferFailed(id: session.id)
        XCTAssertEqual(try repository.pendingSessions().map(\.id), [session.id])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try SessionTransferFiles(root: root).stageSessionAcknowledgement(id: session.id)
        let reopened = SessionTransferFiles(root: root)
        XCTAssertEqual(try reopened.incomingAcknowledgements(), [session.id])
        try repository.acknowledge(id: session.id)
        try reopened.removeIncomingAcknowledgement(id: session.id)
        XCTAssertTrue(try repository.pendingSessions().isEmpty)
        try repository.markTransferFailed(id: session.id)
        XCTAssertEqual(session.syncState, "synced")
    }

    func testCastDurationCoversTheSwingRatherThanOnlyTheConfirmationFrame() {
        let detector = CastingDetector()
        var results: [CastDetectionResult] = []
        detector.onCastDetected = { results.append($0) }
        var time = Date(timeIntervalSinceReferenceDate: 0)
        func sample(acceleration: Double, rotation: Double) {
            time = time.addingTimeInterval(0.02)
            detector.processSample(
                userAccelX: acceleration, userAccelY: 0, userAccelZ: 0,
                rotX: rotation, rotY: 0, rotZ: 0, timestamp: time
            )
        }
        for _ in 0..<5 { sample(acceleration: 0.2, rotation: 2.5) }
        for _ in 0..<6 { sample(acceleration: 3, rotation: 5) }
        sample(acceleration: 0.2, rotation: 0.5)
        sample(acceleration: 0.2, rotation: 0.5)
        XCTAssertEqual(results.count, 1)
        XCTAssertGreaterThan(results.first?.durationMs ?? 0, 100)
    }
}
