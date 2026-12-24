import SwiftUI

// MARK: - COMPANY BANNER TICKER VIEW (ĐỒNG BỘ 1:1 THEO COMPANYBANNERTICKER.KT TRÊN ANDROID)
public struct CompanyBannerTickerView: View {
    public enum BannerType: String {
        case info = "INFO"
        case warning = "WARNING"
        case maintenance = "MAINTENANCE"
    }

    var text: String
    var type: BannerType
    var isActive: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var isAnimating: Bool = false
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var activeAnimKey: String = ""

    public init(
        text: String = "",
        type: BannerType = .info,
        isActive: Bool = false
    ) {
        self.text = text
        self.type = type
        self.isActive = isActive
    }

    private var backgroundColor: Color {
        switch type {
        case .warning:
            return Color(hex: "#FEF3C7")
        case .maintenance:
            return Color(hex: "#F3E8FF")
        case .info:
            return Color(hex: "#EFF6FF")
        }
    }

    private var textColor: Color {
        switch type {
        case .warning:
            return Color(hex: "#92400E")
        case .maintenance:
            return Color(hex: "#6B21A8")
        case .info:
            return Color(hex: "#1E40AF")
        }
    }

    private var borderColor: Color {
        switch type {
        case .warning:
            return Color(hex: "#FCD34D")
        case .maintenance:
            return Color(hex: "#D8B4FE")
        case .info:
            return Color(hex: "#BFDBFE")
        }
    }

    private var iconName: String {
        switch type {
        case .warning:
            return "exclamationmark.triangle.fill"
        case .maintenance:
            return "wrench.and.screwdriver.fill"
        case .info:
            return "megaphone.fill"
        }
    }

    private var cleanedText: String {
        text.replacingOccurrences(of: "\r\n", with: "  •  ")
            .replacingOccurrences(of: "\n", with: "  •  ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var shouldScroll: Bool {
        textWidth > containerWidth + 2 && containerWidth > 0
    }

    private var scrollDuration: Double {
        max(4.0, Double(textWidth + containerWidth) / 45.0)
    }

    public var body: some View {
        if isActive && !cleanedText.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(textColor)

                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Text(cleanedText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(textColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .background(
                                GeometryReader { textGeo in
                                    Color.clear.preference(
                                        key: TickerTextWidthPreferenceKey.self,
                                        value: textGeo.size.width
                                    )
                                }
                            )
                            // Cô lập animation hoàn toàn vào Text (không dùng withAnimation toàn cục gây rò transaction làm đơ điều hướng trên iOS 18/26)
                            .offset(x: shouldScroll ? (isAnimating ? -textWidth : containerWidth) : 0)
                            .animation(
                                shouldScroll && isAnimating
                                    ? Animation.linear(duration: scrollDuration).repeatForever(autoreverses: false)
                                    : nil,
                                value: isAnimating
                            )
                    }
                    .frame(width: w, alignment: .leading)
                    .clipped()
                    .onAppear {
                        if abs(containerWidth - w) > 2 { containerWidth = w }
                        startAnimationIfNeeded()
                    }
                    .onChange(of: Int(w)) { newWInt in
                        let newW = CGFloat(newWInt)
                        if abs(containerWidth - newW) > 2 {
                            containerWidth = newW
                            startAnimationIfNeeded()
                        }
                    }
                }
                .frame(height: 18)
                .onPreferenceChange(TickerTextWidthPreferenceKey.self) { newTextWidth in
                    if abs(textWidth - newTextWidth) > 2 {
                        textWidth = newTextWidth
                        startAnimationIfNeeded()
                    }
                }
                .onChange(of: cleanedText) { _ in
                    activeAnimKey = ""
                    isAnimating = false
                    startAnimationIfNeeded()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        activeAnimKey = ""
                        isAnimating = false
                        startAnimationIfNeeded()
                    } else {
                        isAnimating = false
                        activeAnimKey = ""
                    }
                }
                .onDisappear {
                    isAnimating = false
                    activeAnimKey = ""
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(backgroundColor)
            .overlay(
                Rectangle()
                    .stroke(borderColor, lineWidth: 1)
            )
            .allowsHitTesting(false)
        }
    }

    private func startAnimationIfNeeded() {
        guard shouldScroll else {
            isAnimating = false
            activeAnimKey = ""
            return
        }
        let key = "\(cleanedText)|\(Int(textWidth))|\(Int(containerWidth))"
        guard key != activeAnimKey else { return }
        activeAnimKey = key
        isAnimating = false
        DispatchQueue.main.async {
            guard self.activeAnimKey == key else { return }
            self.isAnimating = true
        }
    }
}

private struct TickerTextWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
