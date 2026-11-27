import Foundation

/// 已结束的出钓记录。传输实际事件，不能用汇总数量伪造事件时间或坐标。
public struct SessionSyncDTO: Codable {
    public var schemaVersion: Int = 2
    public let sessionId: UUID
    public let title: String
    public let startTime: Date
    public let endTime: Date
    public let totalCastsCount: Int
    public let maxCastGForce: Double
    public let activeCaloriesKcal: Double?
    public let avgHeartRate: Double?
    public let maxHeartRate: Double?
    public let isSimulation: Bool
    public let events: [SessionEventDTO]
    var scene: FishingSceneSnapshot? = nil
    var activeDurationSeconds: Double? = nil

    public func validate() throws {
        guard (1...2).contains(schemaVersion) else { throw SessionTransferError.unsupportedVersion }
        let quantities = [maxCastGForce, activeCaloriesKcal, avgHeartRate, maxHeartRate].compactMap { $0 }
        guard endTime >= startTime, totalCastsCount >= 0,
              quantities.allSatisfy({ $0.isFinite && $0 >= 0 }),
              (avgHeartRate == nil) == (maxHeartRate == nil),
              Set(events.map(\.id)).count == events.count else {
            throw SessionTransferError.invalidRecord
        }
        if let activeDurationSeconds,
           !activeDurationSeconds.isFinite || activeDurationSeconds < 0 {
            throw SessionTransferError.invalidRecord
        }
        for event in events {
            if let latitude = event.latitude, !(-90...90).contains(latitude) {
                throw SessionTransferError.invalidRecord
            }
            if let longitude = event.longitude, !(-180...180).contains(longitude) {
                throw SessionTransferError.invalidRecord
            }
            guard (event.latitude == nil) == (event.longitude == nil) else {
                throw SessionTransferError.invalidRecord
            }
        }
    }
}

public struct SessionEventDTO: Codable {
    public let id: UUID
    public let eventType: FishingEventType
    public let timestamp: Date
    public let latitude: Double?
    public let longitude: Double?
}

enum SessionTransferError: LocalizedError {
    case unsupportedVersion
    case invalidRecord
    case unfinishedRecord

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "该记录版本暂不受支持，请更新 App 后重试。"
        case .invalidRecord: return "出钓记录格式或数值不正确。"
        case .unfinishedRecord: return "出钓尚未结束，暂不能同步。"
        }
    }
}
