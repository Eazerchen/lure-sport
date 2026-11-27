import Foundation
import SwiftData

@MainActor
final class SessionRepository {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func startSession(
        isSimulation: Bool, scene: FishingSceneSnapshot = .quickStart, at date: Date = Date()
    ) throws -> FishingSession {
        guard try unfinishedSessions().isEmpty else { throw RepositoryError.unfinishedSession }
        let snapshot = try JSONEncoder().encode(scene)
        let session = FishingSession(title: scene.name, startTime: date)
        session.sceneID = scene.id
        session.sceneSnapshotData = snapshot
        session.isSimulation = isSimulation
        session.lastUpdatedAt = date
        session.activeDurationSeconds = 0
        session.activeSegmentStartedAt = date
        context.insert(session)
        do {
            try context.save()
        } catch {
            context.delete(session)
            throw error
        }
        return session
    }

    func checkpoint(_ session: FishingSession, at date: Date = Date()) throws {
        try updateClock(session, at: date, transition: .checkpoint)
    }

    func pause(_ session: FishingSession, at date: Date = Date()) throws {
        guard session.endTime == nil, !session.isPaused else { return }
        try updateClock(session, at: date, transition: .pause)
    }

    func resume(_ session: FishingSession, at date: Date = Date()) throws {
        guard session.endTime == nil, session.isPaused else { return }
        try updateClock(session, at: date, transition: .resume)
    }

    func finish(_ session: FishingSession, at date: Date = Date()) throws {
        guard session.endTime == nil else { return }
        try updateClock(session, at: date, transition: .finish)
    }

    func recordCatch(_ session: FishingSession, at date: Date = Date()) throws {
        guard session.endTime == nil, !session.isPaused else { return }
        let event = FishingEvent(eventType: .catchFish, timestamp: date)
        context.insert(event)
        session.events.append(event)
        try checkpoint(session, at: date)
    }

    @discardableResult
    func undoLatestCatch(_ session: FishingSession, at date: Date = Date()) throws -> Bool {
        guard session.endTime == nil, !session.isPaused,
              let event = session.events.filter({ $0.eventType == .catchFish })
                .max(by: { $0.timestamp < $1.timestamp }) else { return false }
        session.events.removeAll { $0.id == event.id }
        context.delete(event)
        try checkpoint(session, at: date)
        return true
    }

    func adjustCasts(_ session: FishingSession, by delta: Int, at date: Date = Date()) throws {
        guard session.endTime == nil, !session.isPaused, delta == 1 || delta == -1 else { return }
        let updated = session.totalCastsCount.addingReportingOverflow(delta)
        guard !updated.overflow else { throw RepositoryError.invalidCounts }
        session.totalCastsCount = max(0, updated.partialValue)
        try checkpoint(session, at: date)
    }

    func unfinishedSessions() throws -> [FishingSession] {
        try context.fetch(FetchDescriptor<FishingSession>(
            predicate: #Predicate { $0.endTime == nil },
            sortBy: [SortDescriptor(\.startTime, order: .reverse)]
        ))
    }

    func pendingSessions() throws -> [FishingSession] {
        try context.fetch(FetchDescriptor<FishingSession>(
            predicate: #Predicate {
                $0.endTime != nil && ($0.syncState == "pending" || $0.syncState == "failed")
            },
            sortBy: [SortDescriptor(\.startTime)]
        ))
    }

    func session(id: UUID) throws -> FishingSession? {
        var descriptor = FetchDescriptor<FishingSession>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func acknowledge(id: UUID) throws {
        guard let session = try session(id: id), session.endTime != nil else { return }
        let previousState = session.syncState
        let previousMessage = session.syncFailureMessage
        session.syncState = "synced"
        session.syncFailureMessage = nil
        do {
            try context.save()
        } catch {
            session.syncState = previousState
            session.syncFailureMessage = previousMessage
            throw error
        }
    }

    func markTransferFailed(id: UUID) throws {
        guard let session = try session(id: id), session.syncState != "synced" else { return }
        session.syncState = "failed"
        session.syncFailureMessage = "记录保存在手表，请连接手机后重试。"
        try context.save()
    }

    func markTransferQueued(id: UUID) throws {
        guard let session = try session(id: id), session.syncState != "synced" else { return }
        session.syncState = "pending"
        session.syncFailureMessage = nil
        try context.save()
    }

    func importSession(_ dto: SessionSyncDTO) throws {
        try dto.validate()
        if try session(id: dto.sessionId) != nil {
            try context.save()
            return
        }
        let session = FishingSession(
            id: dto.sessionId, title: dto.title, startTime: dto.startTime,
            endTime: dto.endTime, totalCastsCount: dto.totalCastsCount,
            maxCastGForce: dto.maxCastGForce,
            activeCaloriesKcal: dto.activeCaloriesKcal ?? 0,
            averageHeartRateBpm: dto.avgHeartRate ?? 0,
            maxHeartRateBpm: dto.maxHeartRate ?? 0
        )
        session.isSimulation = dto.isSimulation
        session.hasEnergyData = dto.activeCaloriesKcal != nil
        session.hasHeartRateData = dto.avgHeartRate != nil
        session.lastUpdatedAt = dto.endTime
        session.syncState = "received"
        session.activeDurationSeconds = dto.activeDurationSeconds
        if let scene = dto.scene {
            session.sceneID = scene.id
            session.sceneSnapshotData = try JSONEncoder().encode(scene)
        }
        context.insert(session)
        for item in dto.events {
            let event = FishingEvent(
                id: item.id, eventType: item.eventType, timestamp: item.timestamp,
                latitude: item.latitude, longitude: item.longitude
            )
            context.insert(event)
            session.events.append(event)
        }
        try context.save()
    }

    func savePhoneEdits(
        _ session: FishingSession, sceneOverride: FishingSceneSnapshot?,
        note: String, casts: Int, fish: Int
    ) throws {
        guard session.endTime != nil, casts >= 0, fish >= 0 else { throw RepositoryError.invalidCounts }
        let sceneData = try sceneOverride.map { try JSONEncoder().encode($0) }
        let previous = (session.sceneOverrideData, session.sessionNote, session.correctedCastsCount, session.correctedFishCount)
        session.sceneOverrideData = sceneData
        session.sessionNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        session.correctedCastsCount = casts == session.totalCastsCount ? nil : casts
        session.correctedFishCount = fish == session.totalCatches ? nil : fish
        do {
            try context.save()
        } catch {
            session.sceneOverrideData = previous.0
            session.sessionNote = previous.1
            session.correctedCastsCount = previous.2
            session.correctedFishCount = previous.3
            throw error
        }
    }

    func snapshot(_ session: FishingSession) throws -> SessionSyncDTO {
        guard let end = session.endTime else { throw SessionTransferError.unfinishedRecord }
        let dto = SessionSyncDTO(
            sessionId: session.id, title: session.title, startTime: session.startTime, endTime: end,
            totalCastsCount: session.totalCastsCount, maxCastGForce: session.maxCastGForce,
            activeCaloriesKcal: session.hasEnergyData ? session.activeCaloriesKcal : nil,
            avgHeartRate: session.hasHeartRateData ? session.averageHeartRateBpm : nil,
            maxHeartRate: session.hasHeartRateData ? session.maxHeartRateBpm : nil,
            isSimulation: session.isSimulation,
            events: session.events.sorted { $0.timestamp < $1.timestamp }.map {
                SessionEventDTO(id: $0.id, eventType: $0.eventType, timestamp: $0.timestamp,
                                latitude: $0.latitude, longitude: $0.longitude)
            },
            scene: session.originalScene,
            activeDurationSeconds: session.activeDurationSeconds
        )
        try dto.validate()
        return dto
    }

    private enum ClockTransition { case checkpoint, pause, resume, finish }

    private func updateClock(
        _ session: FishingSession, at date: Date, transition: ClockTransition
    ) throws {
        guard session.endTime == nil else { return }
        let previous = (
            session.activeDurationSeconds, session.activeSegmentStartedAt, session.isPaused,
            session.lastUpdatedAt, session.endTime, session.syncState
        )
        let effectiveDate = max(date, session.startTime)
        if session.activeDurationSeconds == nil {
            session.activeDurationSeconds = max(0, session.lastUpdatedAt.timeIntervalSince(session.startTime))
            session.activeSegmentStartedAt = session.isPaused ? nil : session.lastUpdatedAt
        }
        session.activeDurationSeconds = session.activeDuration(at: effectiveDate)
        session.activeSegmentStartedAt = session.isPaused ? nil : effectiveDate
        session.lastUpdatedAt = effectiveDate
        switch transition {
        case .checkpoint:
            break
        case .pause:
            session.isPaused = true
            session.activeSegmentStartedAt = nil
        case .resume:
            session.isPaused = false
            session.activeSegmentStartedAt = effectiveDate
        case .finish:
            session.endTime = effectiveDate
            session.activeSegmentStartedAt = nil
            session.isPaused = false
            session.syncState = "pending"
        }
        do {
            try context.save()
        } catch {
            session.activeDurationSeconds = previous.0
            session.activeSegmentStartedAt = previous.1
            session.isPaused = previous.2
            session.lastUpdatedAt = previous.3
            session.endTime = previous.4
            session.syncState = previous.5
            throw error
        }
    }
}

private enum RepositoryError: LocalizedError {
    case unfinishedSession
    case invalidCounts

    var errorDescription: String? {
        switch self {
        case .unfinishedSession: return "请先保存上一次中断的出钓记录。"
        case .invalidCounts: return "挥杆数和上鱼数须为零或正整数。"
        }
    }
}
