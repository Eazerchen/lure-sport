import SwiftUI

struct SceneListView: View {
    @ObservedObject var scenes: SceneRepository
    @ObservedObject private var sync = WatchSessionSyncService.shared
    @State private var showingNew = false
    @State private var editingScene: FishingScene?
    @State private var deletingScene: FishingScene?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(sync.sceneStatusText, systemImage: "applewatch")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("同步到手表") { sync.refresh(forceSceneCatalog: true) }
                    if let error = sync.lastError {
                        Text(error).font(.footnote).foregroundStyle(.orange)
                    }
                }
                Section("作钓场景") {
                    if scenes.scenes.isEmpty {
                        Text("添加常去的钓场，也可以在手表直接随手开钓。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(scenes.scenes) { scene in
                        HStack {
                            Button { editingScene = scene } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(scene.name).font(.headline).foregroundStyle(.primary)
                                    Text(scene.targetFish.isEmpty ? "目标鱼种未指定" : scene.targetFish.joined(separator: "、"))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    if !scene.remark.isEmpty {
                                        Text(scene.remark).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            Button {
                                perform { try scenes.setFavorite(scene, to: !scene.isFavorite) }
                            } label: {
                                Image(systemName: scene.isFavorite ? "star.fill" : "star")
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(scene.isFavorite ? "取消常用\(scene.name)" : "设为常用\(scene.name)")
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { deletingScene = scene }
                        }
                    }
                }
                Section {
                    NavigationLink("管理鱼种") { FishSpeciesView(scenes: scenes) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PhoneLogStyle.background.ignoresSafeArea())
            .navigationTitle("场景")
            .toolbar {
                Button { showingNew = true } label: { Label("新建场景", systemImage: "plus") }
            }
            .sheet(isPresented: $showingNew) { SceneEditorView(scenes: scenes) }
            .sheet(item: $editingScene) { SceneEditorView(scenes: scenes, scene: $0) }
            .confirmationDialog("删除这个场景？", isPresented: Binding(
                get: { deletingScene != nil },
                set: { if !$0 { deletingScene = nil } }
            ), titleVisibility: .visible) {
                if let scene = deletingScene {
                    Button("删除\(scene.name)", role: .destructive) {
                        perform { try scenes.deleteScene(scene) }
                        deletingScene = nil
                    }
                }
            } message: {
                Text("已有出钓日志会保留开钓时的场景信息。")
            }
            .alert("操作未完成", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            sync.refresh(forceSceneCatalog: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct SceneEditorView: View {
    @ObservedObject var scenes: SceneRepository
    let scene: FishingScene?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedFish: Set<String>
    @State private var remark: String
    @State private var favorite: Bool
    @State private var addingFish = false
    @State private var customFish = ""
    @State private var errorMessage: String?

    init(scenes: SceneRepository, scene: FishingScene? = nil) {
        self.scenes = scenes
        self.scene = scene
        _name = State(initialValue: scene?.name ?? "")
        _selectedFish = State(initialValue: Set(scene?.targetFish ?? []))
        _remark = State(initialValue: scene?.remark ?? "")
        _favorite = State(initialValue: scene?.isFavorite ?? false)
    }

    private var fishOptions: [String] {
        Array(Set(scenes.species.map(\.name)).union(selectedFish)).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("场景名称") {
                    TextField("例如：水库野钓", text: $name)
                        .accessibilityLabel("场景名称")
                    Toggle("设为常用", isOn: $favorite)
                }
                Section("目标鱼种，可多选") {
                    ForEach(fishOptions, id: \.self) { fish in
                        Button {
                            if selectedFish.contains(fish) { selectedFish.remove(fish) }
                            else { selectedFish.insert(fish) }
                        } label: {
                            HStack {
                                Text(fish).foregroundStyle(.primary)
                                Spacer()
                                if selectedFish.contains(fish) { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityValue(selectedFish.contains(fish) ? "已选中" : "未选中")
                    }
                    Button("添加自定义鱼种") { addingFish = true }
                }
                Section("场景备注，选填") {
                    TextEditor(text: $remark).frame(minHeight: 90)
                        .accessibilityLabel("场景备注")
                }
            }
            .navigationTitle(scene == nil ? "新建场景" : "编辑场景")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("添加鱼种", isPresented: $addingFish) {
                TextField("鱼种名称", text: $customFish)
                Button("取消", role: .cancel) {}
                Button("添加") {
                    do {
                        try scenes.addSpecies(customFish)
                        selectedFish.insert(customFish.trimmingCharacters(in: .whitespacesAndNewlines))
                        customFish = ""
                    } catch { errorMessage = error.localizedDescription }
                }
            }
            .alert("保存未完成", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save() {
        do {
            try scenes.saveScene(
                id: scene?.id, name: name, targetFish: Array(selectedFish),
                remark: remark, isFavorite: favorite
            )
            WatchSessionSyncService.shared.refresh(forceSceneCatalog: true)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct FishSpeciesView: View {
    @ObservedObject var scenes: SceneRepository
    @State private var adding = false
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("常见鱼种") {
                ForEach(scenes.species.filter { !$0.isCustom }) { fish in Text(fish.name) }
            }
            Section("自定义鱼种") {
                ForEach(scenes.species.filter(\.isCustom)) { fish in
                    Text(fish.name)
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                do { try scenes.deleteSpecies(fish) }
                                catch { errorMessage = error.localizedDescription }
                            }
                        }
                }
            }
        }
        .navigationTitle("鱼种")
        .toolbar { Button("添加") { adding = true } }
        .alert("添加鱼种", isPresented: $adding) {
            TextField("鱼种名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("添加") {
                do {
                    try scenes.addSpecies(name)
                    name = ""
                } catch { errorMessage = error.localizedDescription }
            }
        }
        .alert("操作未完成", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}
