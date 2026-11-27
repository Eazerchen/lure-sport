import Foundation
import Combine
import WatchConnectivity

@MainActor
public final class WatchSessionSyncService: NSObject, ObservableObject, WCSessionDelegate {
    public static let shared = WatchSessionSyncService()

    @Published public private(set) var statusText = "等待同步"
    @Published public private(set) var sceneStatusText = "场景待同步"
    @Published public private(set) var lastError: String?
    @Published public private(set) var receivedCount = 0

    private var repository: SessionRepository?
    private var scenes: SceneRepository?
    private var retryTimer: Timer?
    private var isForeground = false
    private var requestedCatalog = false

    override private init() { super.init() }

    func start(repository: SessionRepository, scenes: SceneRepository) {
        self.repository = repository
        self.scenes = scenes
        #if targetEnvironment(simulator)
        refresh()
        #else
        guard WCSession.isSupported() else {
            statusText = "此设备暂不支持手表同步"
            return
        }
        WCSession.default.delegate = self
        if WCSession.default.activationState == .activated { refresh() }
        else { WCSession.default.activate() }
        #endif
    }

    func setForeground(_ foreground: Bool) {
        isForeground = foreground
        retryTimer?.invalidate()
        retryTimer = nil
        guard foreground else { return }
        refresh()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isForeground else { return }
                self.refresh()
            }
        }
    }

    public func refresh(forceSceneCatalog: Bool = false) {
        lastError = nil
        drainInboxes()
        #if targetEnvironment(simulator)
        statusText = "模拟器不支持后台跨设备同步"
        sceneStatusText = "场景保存在当前模拟器"
        #else
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        do {
            let files = try SessionTransferFiles.applicationFiles()
            #if os(watchOS)
            guard WCSession.default.isCompanionAppInstalled else {
                statusText = "请在配对 iPhone 上安装挥杆破空"
                sceneStatusText = "等待手机场景"
                return
            }
            try sendPendingRecords(files: files)
            try sendCatalogReceipt(files: files)
            if let scenes, scenes.revision == 0, !requestedCatalog {
                WCSession.default.transferUserInfo(["scene_request": true])
                requestedCatalog = true
            }
            sceneStatusText = (scenes?.revision ?? 0) > 0 ? "场景已更新" : "等待手机场景"
            #else
            guard WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else {
                statusText = "请连接已安装 App 的 Apple Watch"
                sceneStatusText = "场景等待连接手表"
                return
            }
            try sendCatalog(force: forceSceneCatalog)
            let outstanding = Set(WCSession.default.outstandingUserInfoTransfers.compactMap {
                $0.userInfo["session_saved"] as? String
            })
            for id in try files.pendingAcknowledgements() where !outstanding.contains(id.uuidString) {
                WCSession.default.transferUserInfo(["session_saved": id.uuidString])
            }
            statusText = "同步已就绪"
            #endif
        } catch {
            lastError = "同步未完成：\(error.localizedDescription)"
        }
        #endif
    }

    #if os(watchOS)
    private func sendPendingRecords(files: SessionTransferFiles) throws {
        guard let repository else { return }
        let outstanding = Set(WCSession.default.outstandingFileTransfers.compactMap {
            $0.file.metadata?["session_id"] as? String
        })
        let pending = try repository.pendingSessions()
        for session in pending where !outstanding.contains(session.id.uuidString) {
            let url = try files.outboxFile(for: repository.snapshot(session))
            try repository.markTransferQueued(id: session.id)
            WCSession.default.transferFile(url, metadata: ["session_id": session.id.uuidString])
        }
        statusText = pending.isEmpty ? "暂无待同步记录" : "\(pending.count) 条记录等待手机确认"
    }

    private func sendCatalogReceipt(files: SessionTransferFiles) throws {
        guard let receipt = try files.pendingCatalogReceipt() else { return }
        let alreadyQueued = WCSession.default.outstandingUserInfoTransfers.contains {
            $0.userInfo["scene_catalog_id"] as? String == receipt.catalogID.uuidString &&
            $0.userInfo["scene_revision"] as? Int == receipt.revision
        }
        if !alreadyQueued {
            WCSession.default.transferUserInfo([
                "scene_catalog_id": receipt.catalogID.uuidString, "scene_revision": receipt.revision
            ])
        }
    }
    #endif

    #if os(iOS)
    private func sendCatalog(force: Bool) throws {
        guard let scenes else { return }
        let catalog = try scenes.catalog()
        let acknowledged = scenes.acknowledgedRevision >= catalog.revision
        if force || !acknowledged {
            try WCSession.default.updateApplicationContext([
                "scene_catalog": try JSONEncoder().encode(catalog)
            ])
        }
        sceneStatusText = acknowledged ? "场景已同步到手表" : "场景待同步到手表"
    }
    #endif

    private func drainInboxes() {
        guard let repository else { return }
        do {
            let files = try SessionTransferFiles.applicationFiles()
            #if os(iOS)
            let failures = try files.processInbox { dto in
                try repository.importSession(dto)
                receivedCount += 1
            }
            #else
            for id in try files.incomingAcknowledgements() {
                try repository.acknowledge(id: id)
                try files.removeOutbox(id: id)
                try files.removeIncomingAcknowledgement(id: id)
            }
            let failures = try files.processCatalogInbox { dto in
                guard let scenes = self.scenes else { throw SceneRepositoryError.invalidCatalog }
                try scenes.applyCatalog(dto)
            }
            #endif
            if let failure = failures.first { lastError = "部分数据尚未导入：\(failure)" }
        } catch {
            lastError = "读取待接收数据失败：\(error.localizedDescription)"
        }
    }

    nonisolated public func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        Task { @MainActor in
            if let error { self.lastError = "同步连接失败：\(error.localizedDescription)" }
            else if activationState == .activated { self.refresh(forceSceneCatalog: true) }
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        #if os(watchOS)
        guard let data = applicationContext["scene_catalog"] as? Data else { return }
        do {
            try SessionTransferFiles.applicationFiles().stageIncomingCatalog(data)
            Task { @MainActor in self.refresh() }
        } catch {
            Task { @MainActor in self.lastError = "场景暂未保存，请在手机重试同步。" }
        }
        #endif
    }

    nonisolated public func session(_ session: WCSession, didReceive file: WCSessionFile) {
        #if os(iOS)
        do {
            let data = try Data(contentsOf: file.fileURL)
            try SessionTransferFiles.applicationFiles().stageIncoming(data)
            Task { @MainActor in self.refresh() }
        } catch {
            Task { @MainActor in self.lastError = "接收记录失败，手表会保留原记录以便重试。" }
        }
        #endif
    }

    nonisolated public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        #if os(watchOS)
        guard let value = userInfo["session_saved"] as? String, let id = UUID(uuidString: value) else { return }
        do {
            try SessionTransferFiles.applicationFiles().stageSessionAcknowledgement(id: id)
            Task { @MainActor in self.refresh() }
        } catch {
            Task { @MainActor in self.lastError = "手机已接收，确认状态将在下次同步时重试。" }
        }
        #else
        let requested = userInfo["scene_request"] as? Bool == true
        let catalogID = (userInfo["scene_catalog_id"] as? String).flatMap(UUID.init(uuidString:))
        let revision = userInfo["scene_revision"] as? Int
        Task { @MainActor in
            do {
                if let catalogID, let revision {
                    try self.scenes?.acknowledge(SceneCatalogReceipt(catalogID: catalogID, revision: revision))
                }
                self.refresh(forceSceneCatalog: requested)
            } catch {
                self.lastError = "场景接收确认将在下次同步时重试。"
            }
        }
        #endif
    }

    nonisolated public func session(
        _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?
    ) {
        guard error != nil, let value = fileTransfer.file.metadata?["session_id"] as? String,
              let id = UUID(uuidString: value) else { return }
        Task { @MainActor in
            do { try self.repository?.markTransferFailed(id: id) }
            catch { self.lastError = "保存同步状态失败，记录将保留以便重试。" }
            self.statusText = "同步失败，可重试"
            self.lastError = "记录已保存在手表，连接恢复后会重试同步。"
        }
    }

    nonisolated public func session(
        _ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?
    ) {
        guard error == nil else { return }
        let saved = (userInfoTransfer.userInfo["session_saved"] as? String).flatMap(UUID.init(uuidString:))
        let catalogID = (userInfoTransfer.userInfo["scene_catalog_id"] as? String).flatMap(UUID.init(uuidString:))
        let revision = userInfoTransfer.userInfo["scene_revision"] as? Int
        Task { @MainActor in
            do {
                let files = try SessionTransferFiles.applicationFiles()
                if let saved { try files.removeAcknowledgement(id: saved) }
                if let catalogID, let revision {
                    try files.removeCatalogReceipt(ifMatching: SceneCatalogReceipt(catalogID: catalogID, revision: revision))
                }
            } catch {
                self.lastError = "接收确认将在下次同步时重试。"
            }
        }
    }

    #if os(iOS)
    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated public func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated public func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh(forceSceneCatalog: true) }
    }
    #else
    nonisolated public func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }
    #endif
}
