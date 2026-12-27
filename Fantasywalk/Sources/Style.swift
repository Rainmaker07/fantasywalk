import SwiftUI

extension Color {
    static let gold = Color(red: 1, green: 0.85, blue: 0.54)
    static let night = Color(red: 0.07, green: 0.12, blue: 0.15)
    static let ink = Color(red: 0.24, green: 0.16, blue: 0.09)
    static let paper = Color(red: 0.94, green: 0.88, blue: 0.74)
    static let marker = Color(red: 0.80, green: 0.24, blue: 0.18)
}

extension Font {
    static func inscription(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Marcellus-Regular", size: size, relativeTo: style)
    }
}

extension Double {
    var km: String {
        let digits = self < 100 && self != rounded() ? 1 : 0
        return formatted(.number.precision(.fractionLength(digits))) + " km"
    }
}

struct TrailBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Capsule().fill(Color.gold).frame(width: max(8, geo.size.width * min(max(value, 0), 1)))
                }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.footnote).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
