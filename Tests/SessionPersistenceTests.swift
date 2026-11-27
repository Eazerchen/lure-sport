import XCTest
import SwiftData
@testable import LurePhone

final class SessionPersistenceTests: XCTestCase {
    @MainActor
    private func container(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([
            Rod.self, Reel.self, FishingLine.self, Lure.self, TackleCombo.self,
            FishingSession.self, FishingEvent.self
        ])
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(for: schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = false
        return container
    }

    @MainActor
    private func record(in repository: SessionRepository) throws -> FishingSession {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        session.totalCastsCount = 24
        session.maxCastGForce = 3.2
        let bite = FishingEvent(eventType: .bite, timestamp: start.addingTimeInterval(20))
        let catchFish = FishingEvent(eventType: .catchFish, timestamp: start.addingTimeInterval(40))
        repository.context.insert(bite)
        repository.context.insert(catchFish)
        session.events.append(contentsOf: [bite, catchFish])
        try repository.finish(session, at: start.addingTimeInterval(60))
        return session
    }

    @MainActor
    func testFinishedSessionSurvivesOpeningANewContainer() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sessions.store")
        let first = try container(at: url)
        let original = try record(in: SessionRepository(context: first.mainContext))
        let id = original.id
        let eventIDs = Set(original.events.map(\.id))

        let reopened = try container(at: url)
        let repository = SessionRepository(context: reopened.mainContext)
        let restored = try XCTUnwrap(repository.session(id: id))
        XCTAssertEqual(restored.totalCastsCount, 24)
        XCTAssertTrue(restored.events.contains { $0.eventType == .bite }, "旧版事件仍能从磁盘读取")
        XCTAssertEqual(restored.totalCatches, 1)
        XCTAssertEqual(restored.durationSeconds, 60)
        XCTAssertEqual(Set(restored.events.map(\.id)), eventIDs)
        XCTAssertEqual(try repository.pendingSessions().map(\.id), [id])
    }

    @MainActor
    func testInterruptedSessionUsesLastCheckpointForEndTime() throws {
        let database = try container()
        let repository = SessionRepository(context: database.mainContext)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = try repository.startSession(isSimulation: true, at: start)
        session.totalCastsCount = 7
        try repository.checkpoint(session, at: start.addingTimeInterval(25))
        XCTAssertEqual(try repository.unfinishedSessions().count, 1)
        try repository.finish(session, at: session.lastUpdatedAt)
        XCTAssertEqual(session.durationSeconds, 25)
        XCTAssertEqual(session.totalCastsCount, 7)
        XCTAssertTrue(try repository.unfinishedSessions().isEmpty)
    }

    @MainActor
    func testDuplicateDeliveryPreservesEventsAndPhoneEdits() throws {
        let watchDatabase = try container()
        let watch = SessionRepository(context: watchDatabase.mainContext)
        let original = try record(in: watch)
        let dto = try watch.snapshot(original)
        let decoded = try JSONDecoder().decode(SessionSyncDTO.self, from: JSONEncoder().encode(dto))
        let phoneDatabase = try container()
        let phone = SessionRepository(context: phoneDatabase.mainContext)
        try phone.importSession(decoded)
        let received = try XCTUnwrap(phone.session(id: dto.sessionId))
        received.title = "我的水库复盘"
        try phone.context.save()
        try phone.importSession(decoded)
        XCTAssertEqual(try phone.context.fetchCount(FetchDescriptor<FishingSession>()), 1)
        XCTAssertEqual(try phone.context.fetchCount(FetchDescriptor<FishingEvent>()), 2)
        XCTAssertEqual(received.title, "我的水库复盘")
        XCTAssertEqual(Set(received.events.map(\.id)), Set(original.events.map(\.id)))
        XCTAssertTrue(received.isSimulation)
        XCTAssertFalse(received.hasHeartRateData)
        XCTAssertFalse(received.hasEnergyData)
        XCTAssertTrue(received.events.allSatisfy { $0.latitude == nil && $0.longitude == nil })
    }

    @MainActor
    func testMissingMetricsRemainMissingButExplicitZeroEnergyIsKept() throws {
        let database = try container()
        let repository = SessionRepository(context: database.mainContext)
        let session = try record(in: repository)
        XCTAssertNil(try repository.snapshot(session).activeCaloriesKcal)
        session.hasEnergyData = true
        session.activeCaloriesKcal = 0
        XCTAssertEqual(try repository.snapshot(session).activeCaloriesKcal, 0)
        XCTAssertNil(try repository.snapshot(session).avgHeartRate)
    }

    @MainActor
    func testInboxRetainsFailedSaveAndAcknowledgesOnlyAfterRetry() throws {
        let database = try container()
        let repository = SessionRepository(context: database.mainContext)
        let dto = try repository.snapshot(record(in: repository))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = SessionTransferFiles(root: root)
        try files.stageIncoming(JSONEncoder().encode(dto))
        enum SaveFailure: Error { case diskUnavailable }
        let failures = try files.processInbox { _ in throw SaveFailure.diskUnavailable }
        XCTAssertEqual(failures.count, 1)
        XCTAssertTrue(try files.pendingAcknowledgements().isEmpty)
        var imports = 0
        let reopened = SessionTransferFiles(root: root)
        XCTAssertTrue(try reopened.processInbox { _ in imports += 1 }.isEmpty)
        XCTAssertEqual(imports, 1)
        XCTAssertEqual(try reopened.pendingAcknowledgements(), [dto.sessionId])
        _ = try reopened.processInbox { _ in XCTFail("已处理的收件包不能再次导入") }
        try repository.acknowledge(id: dto.sessionId)
        XCTAssertTrue(try repository.pendingSessions().isEmpty)
    }

    @MainActor
    func testFailedAcknowledgementRemainsPendingInCurrentContext() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sessions.store")
        let writable = try container(at: url)
        let session = try record(in: SessionRepository(context: writable.mainContext))
        let schema = writable.schema
        let readOnly = try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        ])
        readOnly.mainContext.autosaveEnabled = false
        let repository = SessionRepository(context: readOnly.mainContext)
        XCTAssertThrowsError(try repository.acknowledge(id: session.id))
        XCTAssertEqual(try repository.session(id: session.id)?.syncState, "pending")
        XCTAssertEqual(try repository.pendingSessions().map(\.id), [session.id])
    }

    @MainActor
    func testUnreadableOrFutureVersionDoesNotBlockValidRecords() throws {
        let database = try container()
        let repository = SessionRepository(context: database.mainContext)
        let dto = try repository.snapshot(record(in: repository))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = SessionTransferFiles(root: root)
        var future = dto
        future.schemaVersion = 99
        try files.stageIncoming(JSONEncoder().encode(future))
        try files.stageIncoming(Data("not-json".utf8))
        try files.stageIncoming(JSONEncoder().encode(dto))
        var imported: [UUID] = []
        let failures = try files.processInbox { imported.append($0.sessionId) }
        XCTAssertEqual(failures.count, 2)
        XCTAssertEqual(imported, [dto.sessionId])
        XCTAssertEqual(try files.pendingAcknowledgements(), [dto.sessionId])
    }
}
