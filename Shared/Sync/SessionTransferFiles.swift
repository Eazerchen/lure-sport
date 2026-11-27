import Foundation

/// WCSession 的临时文件先落入持久收件箱，导入成功后才排入回执。
struct SessionTransferFiles {
    let root: URL

    static func applicationFiles() throws -> SessionTransferFiles {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        return SessionTransferFiles(root: support.appendingPathComponent("SessionTransfers", isDirectory: true))
    }

    private func directory(_ name: String) throws -> URL {
        var url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return url
    }

    func stageIncoming(_ data: Data) throws {
        try stage(data, in: "Inbox")
    }

    func stageIncomingCatalog(_ data: Data) throws {
        try stage(data, in: "SceneInbox")
    }

    private func stage(_ data: Data, in folder: String) throws {
        let url = try directory(folder).appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
        try data.write(to: url, options: .atomic)
    }

    func outboxFile(for dto: SessionSyncDTO) throws -> URL {
        let url = try directory("Outbox").appendingPathComponent(dto.sessionId.uuidString).appendingPathExtension("json")
        try JSONEncoder().encode(dto).write(to: url, options: .atomic)
        return url
    }

    func removeOutbox(id: UUID) throws {
        let url = try directory("Outbox").appendingPathComponent(id.uuidString).appendingPathExtension("json")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func queueAcknowledgement(id: UUID) throws {
        let url = try directory("Acknowledgements").appendingPathComponent(id.uuidString)
        try Data().write(to: url, options: .atomic)
    }

    func pendingAcknowledgements() throws -> [UUID] {
        try FileManager.default.contentsOfDirectory(at: directory("Acknowledgements"), includingPropertiesForKeys: nil)
            .compactMap { UUID(uuidString: $0.lastPathComponent) }
    }

    func removeAcknowledgement(id: UUID) throws {
        let url = try directory("Acknowledgements").appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func stageSessionAcknowledgement(id: UUID) throws {
        let url = try directory("IncomingAcknowledgements").appendingPathComponent(id.uuidString)
        try Data().write(to: url, options: .atomic)
    }

    func incomingAcknowledgements() throws -> [UUID] {
        try FileManager.default.contentsOfDirectory(
            at: directory("IncomingAcknowledgements"), includingPropertiesForKeys: nil
        ).compactMap { UUID(uuidString: $0.lastPathComponent) }
    }

    func removeIncomingAcknowledgement(id: UUID) throws {
        let url = try directory("IncomingAcknowledgements").appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func pendingCatalogReceipt() throws -> SceneCatalogReceipt? {
        let url = try directory("CatalogReceipt").appendingPathComponent("latest.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(SceneCatalogReceipt.self, from: Data(contentsOf: url))
    }

    private func queueCatalogReceipt(_ receipt: SceneCatalogReceipt) throws {
        if let previous = try pendingCatalogReceipt(),
           previous.catalogID == receipt.catalogID, previous.revision > receipt.revision { return }
        let url = try directory("CatalogReceipt").appendingPathComponent("latest.json")
        try JSONEncoder().encode(receipt).write(to: url, options: .atomic)
    }

    func removeCatalogReceipt(ifMatching receipt: SceneCatalogReceipt) throws {
        guard try pendingCatalogReceipt() == receipt else { return }
        let url = try directory("CatalogReceipt").appendingPathComponent("latest.json")
        try FileManager.default.removeItem(at: url)
    }

    func processInbox(importSession: (SessionSyncDTO) throws -> Void) throws -> [String] {
        try processFiles(
            in: "Inbox", as: SessionSyncDTO.self,
            validate: { try $0.validate() }, save: importSession,
            acknowledge: { try queueAcknowledgement(id: $0.sessionId) }
        )
    }

    func processCatalogInbox(applyCatalog: (SceneCatalogDTO) throws -> Void) throws -> [String] {
        try processFiles(
            in: "SceneInbox", as: SceneCatalogDTO.self,
            validate: { try $0.validate() }, save: applyCatalog,
            acknowledge: {
                try queueCatalogReceipt(SceneCatalogReceipt(catalogID: $0.catalogID, revision: $0.revision))
            }
        )
    }

    private func processFiles<Payload: Decodable>(
        in folder: String, as type: Payload.Type,
        validate: (Payload) throws -> Void,
        save: (Payload) throws -> Void,
        acknowledge: (Payload) throws -> Void
    ) throws -> [String] {
        let inbox = try directory(folder)
        let files = try FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        var failures: [String] = []
        for file in files {
            let payload: Payload
            do {
                payload = try JSONDecoder().decode(type, from: Data(contentsOf: file))
                try validate(payload)
            } catch {
                let destination = try directory("Unreadable").appendingPathComponent(file.lastPathComponent)
                try FileManager.default.moveItem(at: file, to: destination)
                failures.append(error.localizedDescription)
                continue
            }
            do {
                try save(payload)
                try acknowledge(payload)
                try FileManager.default.removeItem(at: file)
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        return failures
    }
}
