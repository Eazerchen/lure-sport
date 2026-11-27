import Foundation

struct FishingStatistics {
    let sessions: [FishingSession]

    var sessionCount: Int { sessions.count }
    var totalCasts: Decimal { sessions.reduce(.zero) { $0 + Decimal($1.effectiveCastsCount) } }
    var totalFish: Decimal { sessions.reduce(.zero) { $0 + Decimal($1.effectiveFishCount) } }
    var totalDuration: TimeInterval { sessions.reduce(0) { $0 + $1.durationSeconds } }

    var fishPerHundredCasts: Double? {
        let eligible = sessions.filter { $0.effectiveCastsCount > 0 }
        let casts = eligible.reduce(Decimal.zero) { $0 + Decimal($1.effectiveCastsCount) }
        guard casts > 0 else { return nil }
        let fish = eligible.reduce(Decimal.zero) { $0 + Decimal($1.effectiveFishCount) }
        return NSDecimalNumber(decimal: fish / casts * 100).doubleValue
    }
}
