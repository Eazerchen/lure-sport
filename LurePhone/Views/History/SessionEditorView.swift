import SwiftUI

enum SessionSceneSelection: Hashable {
    case original, retained, quick, scene(UUID)

    init(session: FishingSession) {
        self = session.sceneOverrideData == nil ? .original : .retained
    }

    func snapshot(for session: FishingSession, scenes: [FishingScene]) throws -> FishingSceneSnapshot? {
        switch self {
        case .original: return nil
        case .retained: return session.effectiveScene
        case .quick: return .quickStart
        case .scene(let id):
            guard let scene = scenes.first(where: { $0.id == id }) else {
                throw SceneRepositoryError.missingScene
            }
            return scene.snapshot
        }
    }
}

struct SessionEditorView: View {
    let session: FishingSession
    @ObservedObject var scenes: SceneRepository
    @Environment(\.dismiss) private var dismiss
    @State private var sceneSelection: SessionSceneSelection
    @State private var note: String
    @State private var casts: String
    @State private var fish: String
    @State private var errorMessage: String?

    init(session: FishingSession, scenes: SceneRepository) {
        self.session = session
        self.scenes = scenes
        _note = State(initialValue: session.sessionNote)
        _casts = State(initialValue: String(session.effectiveCastsCount))
        _fish = State(initialValue: String(session.effectiveFishCount))
        _sceneSelection = State(initialValue: SessionSceneSelection(session: session))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("日志归类") {
                    Picker("场景", selection: $sceneSelection) {
                        Text("开钓场景 · \(session.originalScene?.name ?? session.title)").tag(SessionSceneSelection.original)
                        Text("随手开钓").tag(SessionSceneSelection.quick)
                        if session.sceneOverrideData != nil {
                            Text("\(session.effectiveScene.name)（已归类）").tag(SessionSceneSelection.retained)
                        }
                        ForEach(scenes.scenes) { scene in Text(scene.name).tag(SessionSceneSelection.scene(scene.id)) }
                    }
                }
                Section {
                    LabeledContent("挥杆数") {
                        TextField("挥杆数", text: $casts)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("上鱼数") {
                        TextField("上鱼数", text: $fish)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("有效计数")
                } footer: {
                    Text("修正值用于日志和统计，手表原始记录仍可在详情中查看。")
                }
                Section("日志备注") {
                    TextEditor(text: $note).frame(minHeight: 120)
                        .accessibilityLabel("日志备注")
                }
            }
            .navigationTitle("编辑日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
            }
            .alert("保存未完成", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save() {
        guard let casts = Int(casts.trimmingCharacters(in: .whitespacesAndNewlines)),
              let fish = Int(fish.trimmingCharacters(in: .whitespacesAndNewlines)),
              casts >= 0, fish >= 0 else {
            errorMessage = "挥杆数和上鱼数须为零或正整数。"
            return
        }
        do {
            let override = try sceneSelection.snapshot(for: session, scenes: scenes.scenes)
            guard let repository = LocalDataController.shared.repository else { return }
            try repository.savePhoneEdits(session, sceneOverride: override, note: note, casts: casts, fish: fish)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
