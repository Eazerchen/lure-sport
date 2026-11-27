import Foundation
import Combine
import HealthKit
import CoreMotion
import WatchKit

@MainActor
public final class FishingWorkoutManager: NSObject, ObservableObject {
    public static let shared = FishingWorkoutManager()

    @Published public private(set) var isActive = false
    @Published public private(set) var isPaused = false
    @Published public private(set) var isFinishing = false
    @Published public private(set) var totalCastsCount = 0
    @Published public private(set) var currentHeartRate: Double?
    @Published public private(set) var activeCalories: Double?
    @Published public private(set) var sessionDuration: TimeInterval = 0
    @Published public private(set) var recentCatchesCount = 0
    @Published public private(set) var maxCastGForce: Double = 0
    @Published public private(set) var recoveredSession: FishingSession?
    @Published public private(set) var healthNotice: String?
    @Published public var storageError: String?

    private let healthStore = HKHealthStore()
    private var workoutSession: HKWorkoutSession?
    private var workoutBuilder: HKLiveWorkoutBuilder?
    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "luresport.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private var motionGeneration = UUID()
    private var durationTimer: Timer?
    private var currentSession: FishingSession?
    private var lastCheckpointAttempt = Date.distantPast

    private var repository: SessionRepository? { LocalDataController.shared.repository }
    public var sceneName: String { currentSession?.effectiveScene.name ?? "随手开钓" }

    override private init() {
        super.init()
        loadInterruptedSession()
    }

    public func loadInterruptedSession() {
        guard !isActive else { return }
        do { recoveredSession = try repository?.unfinishedSessions().first }
        catch { storageError = "读取未完成记录失败：\(error.localizedDescription)" }
    }

    func startSession(scene: FishingSceneSnapshot = .quickStart) async throws {
        guard !isActive, !isFinishing else { return }
        guard let repository else { throw SessionStartError.databaseUnavailable }
        healthNotice = nil
        storageError = nil

        var useHealthKit = false
        #if !targetEnvironment(simulator)
        if HKHealthStore.isHealthDataAvailable() {
            do {
                try await healthStore.requestAuthorization(
                    toShare: [HKObjectType.workoutType()],
                    read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
                )
                useHealthKit = healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
            } catch {
                healthNotice = "Apple 健康暂不可用，仍可在前台记录出钓。"
            }
        }
        if !useHealthKit {
            healthNotice = "未启用体能训练，仍可记录出钓；后台自动计数可能中断。"
        }
        #endif

        #if targetEnvironment(simulator)
        let isSimulation = true
        #else
        let isSimulation = false
        #endif

        let session = try repository.startSession(isSimulation: isSimulation, scene: scene)
        currentSession = session
        totalCastsCount = 0
        currentHeartRate = nil
        activeCalories = nil
        sessionDuration = 0
        recentCatchesCount = 0
        maxCastGForce = 0
        isPaused = false
        lastCheckpointAttempt = session.startTime

        #if !targetEnvironment(simulator)
        if useHealthKit {
            do {
                let configuration = HKWorkoutConfiguration()
                configuration.activityType = .fishing
                configuration.locationType = .outdoor
                let workout = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
                let builder = workout.associatedWorkoutBuilder()
                workoutSession = workout
                workoutBuilder = builder
                workout.delegate = self
                builder.delegate = self
                builder.dataSource = HKLiveWorkoutDataSource(
                    healthStore: healthStore, workoutConfiguration: configuration
                )
                workout.startActivity(with: session.startTime)
                try await builder.beginCollection(at: session.startTime)
            } catch {
                workoutSession?.end()
                workoutBuilder?.discardWorkout()
                workoutSession = nil
                workoutBuilder = nil
                healthNotice = "体能训练未启动，仍可在前台记录出钓。"
            }
        }
        #endif

        isActive = true
        startMotionSampling()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, let session = self.currentSession else { return }
                self.sessionDuration = session.durationSeconds
                if Date().timeIntervalSince(self.lastCheckpointAttempt) >= 10 { self.checkpoint() }
            }
        }
        WKInterfaceDevice.current().play(.start)
    }

    public func pauseSession() {
        guard isActive, !isPaused, let session = currentSession, let repository else { return }
        checkpoint()
        do {
            try repository.pause(session)
            isPaused = true
            sessionDuration = session.durationSeconds
            stopMotionSampling()
            if workoutSession?.state == .running { workoutSession?.pause() }
            storageError = nil
        } catch {
            storageError = "暂停未保存，请重试：\(error.localizedDescription)"
        }
    }

    public func resumeSession() {
        guard isActive, isPaused, let session = currentSession, let repository else { return }
        do {
            try repository.resume(session)
            isPaused = false
            if workoutSession?.state == .paused { workoutSession?.resume() }
            startMotionSampling()
            storageError = nil
        } catch {
            storageError = "继续作钓未保存，请重试：\(error.localizedDescription)"
        }
    }

    public func checkpoint() {
        guard isActive, let session = currentSession, let repository else { return }
        lastCheckpointAttempt = Date()
        session.totalCastsCount = totalCastsCount
        session.maxCastGForce = maxCastGForce
        if let activeCalories {
            session.activeCaloriesKcal = activeCalories
            session.hasEnergyData = true
        }
        do {
            try repository.checkpoint(session)
            storageError = nil
        } catch {
            storageError = "本次记录暂未保存，请重试：\(error.localizedDescription)"
        }
    }

    public func stopSession() async {
        guard isActive, !isFinishing, let session = currentSession, let repository else { return }
        checkpoint()
        do {
            try repository.finish(session)
        } catch {
            storageError = "结束保存失败，记录仍保留在当前页面：\(error.localizedDescription)"
            return
        }
        isFinishing = true
        isActive = false
        isPaused = false
        durationTimer?.invalidate()
        durationTimer = nil
        stopMotionSampling()
        currentSession = nil
        storageError = nil
        WatchSessionSyncService.shared.refresh()
        WKInterfaceDevice.current().play(.stop)

        if let workout = workoutSession, workout.state != .ended { workout.end() }
        if let builder = workoutBuilder {
            do {
                try await builder.endCollection(at: session.endTime!)
                _ = try await builder.finishWorkout()
            } catch {
                healthNotice = "出钓记录已保存，但本次体能训练未能完整写入 Apple 健康。"
            }
        }
        workoutSession = nil
        workoutBuilder = nil
        isFinishing = false
    }

    public func saveInterruptedSession() {
        guard let session = recoveredSession, let repository else { return }
        do {
            // 按最后持久化的时间结束，不能把 App 退出后的时间算作作钓时长。
            try repository.finish(session, at: session.lastUpdatedAt)
            storageError = nil
            loadInterruptedSession()
            WatchSessionSyncService.shared.refresh()
        } catch {
            storageError = "保存中断记录失败：\(error.localizedDescription)"
        }
    }

    public func markCatch() {
        guard isActive, !isPaused, let session = currentSession, let repository else { return }
        do {
            try repository.recordCatch(session)
            storageError = nil
        } catch {
            storageError = "中鱼记录暂未保存：\(error.localizedDescription)"
        }
        recentCatchesCount = session.totalCatches
        WKInterfaceDevice.current().play(.click)
    }

    public func undoCatch() {
        guard isActive, !isPaused, let session = currentSession, let repository else { return }
        do {
            if try repository.undoLatestCatch(session) { WKInterfaceDevice.current().play(.click) }
            storageError = nil
        } catch {
            storageError = "撤销暂未保存：\(error.localizedDescription)"
        }
        recentCatchesCount = session.totalCatches
    }

    public func adjustCasts(by delta: Int) {
        guard isActive, !isPaused, let session = currentSession, let repository else { return }
        do {
            try repository.adjustCasts(session, by: delta)
            storageError = nil
        } catch {
            storageError = "挥杆修正暂未保存：\(error.localizedDescription)"
        }
        totalCastsCount = session.totalCastsCount
    }

    private func stopMotionSampling() {
        motionGeneration = UUID()
        motionManager.stopDeviceMotionUpdates()
    }

    private func startMotionSampling() {
        #if !targetEnvironment(simulator)
        guard motionManager.isDeviceMotionAvailable else {
            healthNotice = "动作采样暂不可用，可在作钓操作中手动修正挥杆。"
            return
        }
        let generation = UUID()
        motionGeneration = generation
        let detector = CastingDetector(orientation: .castingHand, config: .standard)
        detector.onCastDetected = { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, !self.isPaused, self.motionGeneration == generation else { return }
                self.totalCastsCount += 1
                self.maxCastGForce = max(self.maxCastGForce, result.peakGForce)
                self.checkpoint()
                WKInterfaceDevice.current().play(.directionUp)
            }
        }
        motionManager.deviceMotionUpdateInterval = 0.02
        motionManager.startDeviceMotionUpdates(to: motionQueue) { motion, _ in
            guard let motion else { return }
            detector.processSample(
                userAccelX: motion.userAcceleration.x, userAccelY: motion.userAcceleration.y,
                userAccelZ: motion.userAcceleration.z, rotX: motion.rotationRate.x,
                rotY: motion.rotationRate.y, rotZ: motion.rotationRate.z,
                timestamp: Date(timeIntervalSinceReferenceDate: motion.timestamp)
            )
        }
        #endif
    }
}

private enum SessionStartError: LocalizedError {
    case databaseUnavailable
    var errorDescription: String? { "本地数据库未能打开，请重新启动 App 后重试。" }
}

extension FishingWorkoutManager: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated public func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        Task { @MainActor in
            guard self.workoutSession === workoutSession, self.isActive else { return }
            switch toState {
            case .ended: await self.stopSession()
            case .paused: self.pauseSession()
            case .running:
                if self.isPaused { self.resumeSession() }
            default: break
            }
        }
    }

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.workoutSession === workoutSession else { return }
            self.healthNotice = "体能训练已中断，正在保存出钓记录。"
            await self.stopSession()
        }
    }

    nonisolated public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated public func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        for type in collectedTypes {
            guard let quantityType = type as? HKQuantityType,
                  let statistics = workoutBuilder.statistics(for: quantityType) else { continue }
            let identifier = quantityType.identifier
            guard identifier == HKQuantityTypeIdentifier.heartRate.rawValue ||
                  identifier == HKQuantityTypeIdentifier.activeEnergyBurned.rawValue else { continue }
            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            let latest = identifier == HKQuantityTypeIdentifier.heartRate.rawValue
                ? statistics.mostRecentQuantity()?.doubleValue(for: bpmUnit) : nil
            // 仅查询与统计量相符的单位，避免将热量按 bpm 或心率按 kcal 读取。
            let average = identifier == HKQuantityTypeIdentifier.heartRate.rawValue
                ? statistics.averageQuantity()?.doubleValue(for: bpmUnit) : nil
            let maximum = identifier == HKQuantityTypeIdentifier.heartRate.rawValue
                ? statistics.maximumQuantity()?.doubleValue(for: bpmUnit) : nil
            let energy = identifier == HKQuantityTypeIdentifier.activeEnergyBurned.rawValue
                ? statistics.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil
            Task { @MainActor in
                guard self.isActive, !self.isPaused,
                      self.workoutBuilder === workoutBuilder, let session = self.currentSession else { return }
                if identifier == HKQuantityTypeIdentifier.heartRate.rawValue {
                    self.currentHeartRate = latest
                    if let average, let maximum {
                        session.averageHeartRateBpm = average
                        session.maxHeartRateBpm = maximum
                        session.hasHeartRateData = true
                    }
                } else if let energy {
                    self.activeCalories = energy
                }
            }
        }
    }
}
