import SwiftUI

enum LureBrand {
    static let deep = Color(red: 11 / 255, green: 44 / 255, blue: 39 / 255)
    static let lime = Color(red: 215 / 255, green: 246 / 255, blue: 114 / 255)
    static let mist = Color(red: 182 / 255, green: 207 / 255, blue: 195 / 255)
}

struct LureBrandMark: View {
    var body: some View {
        Image("LureMark")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
