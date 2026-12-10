import SwiftUI

/// The Move, Train and Habits rings. Each stops at a full circle: going over a target earns nothing extra.
struct TriRingsView: View {
    var move: Double
    var train: Double
    var habits: Double
    var lineWidth: CGFloat = 14
    var spacing: CGFloat = 3

    static let moveColor = Color(light: 0xD32F48, dark: 0xFA4D66)
    static let trainColor = Color(light: 0x4C8A12, dark: 0xC4F278)
    static let habitsColor = Color(light: 0x14809F, dark: 0x66D9F2)

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                ring(move, color: Self.moveColor, inset: 0, size: size)
                ring(train, color: Self.trainColor, inset: lineWidth + spacing, size: size)
                ring(habits, color: Self.habitsColor, inset: (lineWidth + spacing) * 2, size: size)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Move \(percent(move)) percent, Train \(percent(train)) percent, Habits \(percent(habits)) percent")
    }

    private func percent(_ value: Double) -> Int { Int((min(1, max(0, value)) * 100).rounded()) }

    private func ring(_ fraction: Double, color: Color, inset: CGFloat, size: CGFloat) -> some View {
        let diameter = max(0, size - inset * 2 - lineWidth)
        let value = min(1, max(0, fraction))
        return ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: value)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if value >= 1 {
                Image(systemName: "checkmark")
                    .font(.system(size: lineWidth * 0.6, weight: .black))
                    .foregroundStyle(Color(light: 0xFFFFFF, dark: 0x17191B))
                    .offset(y: -diameter / 2)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}
