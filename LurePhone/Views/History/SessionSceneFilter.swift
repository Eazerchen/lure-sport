import SwiftUI

struct SessionSceneFilter: View {
    let sessions: [FishingSession]
    @Binding var selection: String

    private var options: [(id: String, name: String)] {
        var names: [String: String] = [:]
        for session in sessions.sorted(by: { $0.startTime > $1.startTime }) {
            if let id = session.effectiveScene.id?.uuidString, names[id] == nil {
                names[id] = session.effectiveScene.name
            }
        }
        return names.map { (id: $0.key, name: $0.value) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        Picker("场景", selection: $selection) {
            Text("全部场景").tag("all")
            Text("随手开钓").tag("quick")
            ForEach(options, id: \.id) { option in Text(option.name).tag(option.id) }
        }
        .pickerStyle(.menu)
        .onChange(of: options.map(\.id), initial: true) { _, _ in
            selection = Self.validSelection(selection, sessions: sessions)
        }
    }

    static func validSelection(_ selection: String, sessions: [FishingSession]) -> String {
        if selection == "all" || selection == "quick" { return selection }
        return sessions.contains { $0.effectiveScene.id?.uuidString == selection } ? selection : "all"
    }

    static func matches(_ session: FishingSession, selection: String) -> Bool {
        if selection == "all" { return true }
        if selection == "quick" { return session.effectiveScene.id == nil }
        return session.effectiveScene.id?.uuidString == selection
    }
}

func fishRateText(_ rate: Double?) -> String {
    guard let rate else { return "—" }
    return rate.formatted(.number.precision(.fractionLength(0...2)))
}

func fishingDurationText(_ duration: TimeInterval) -> String {
    let seconds = Int(duration)
    if seconds >= 3600 { return "\(seconds / 3600)小时\(seconds / 60 % 60)分" }
    return "\(seconds / 60)分\(seconds % 60)秒"
}
