import SwiftUI
import UIKit

enum PhoneLogStyle {
    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.10, blue: 0.09, alpha: 1)
            : UIColor(red: 0.95, green: 0.95, blue: 0.91, alpha: 1)
    })
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.16, blue: 0.14, alpha: 1)
            : UIColor(red: 0.99, green: 0.99, blue: 0.97, alpha: 1)
    })
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.84, green: 0.96, blue: 0.45, alpha: 1)
            : UIColor(red: 0.10, green: 0.35, blue: 0.27, alpha: 1)
    })
}

struct LogMetric: View {
    let label: String
    let value: String
    var onDark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(onDark ? LureBrand.lime : Color.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(onDark ? LureBrand.mist : Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct LogWaterlines: View {
    var body: some View {
        Canvas { context, size in
            for line in 0..<8 {
                let inset = CGFloat(line) * 12
                var path = Path()
                path.move(to: CGPoint(x: size.width * 0.49 + inset, y: -18))
                path.addCurve(
                    to: CGPoint(x: size.width + 20, y: size.height * 0.71 + inset),
                    control1: CGPoint(x: size.width * 0.55 + inset, y: size.height * 0.57),
                    control2: CGPoint(x: size.width * 0.70, y: size.height * 0.77 + inset)
                )
                context.stroke(path, with: .color(LureBrand.mist.opacity(0.16)), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

extension View {
    func logPanel() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PhoneLogStyle.paper, in: RoundedRectangle(cornerRadius: 18))
    }
}
