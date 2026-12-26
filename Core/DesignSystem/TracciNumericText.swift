import SwiftUI

struct TracciNumericText: View {
    let text: String
    var value: Double? = nil
    var font: Font = AppTypography.captionMedium
    var color: Color = AppColors.textPrimary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let numericValue = value ?? Self.parseValue(from: text)
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .monospacedDigit()
            .contentTransition(
                reduceMotion || numericValue == nil
                    ? .opacity
                    : .numericText(value: numericValue ?? 0)
            )
            .animation(
                AppMotion.animation(AppMotion.quick, reduceMotion: reduceMotion),
                value: text
            )
            .accessibilityLabel(text)
    }

    static func parseValue(from text: String) -> Double? {
        let filtered = text.filter { $0.isNumber || $0 == "." || $0 == "-" }
        guard !filtered.isEmpty, filtered.contains(where: \.isNumber) else { return nil }
        return Double(filtered)
    }
}
