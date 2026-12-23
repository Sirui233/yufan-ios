import SwiftUI

struct RingProgressView: View {
    let consumed: Double
    let allowance: Double
    var size: CGFloat = 122

    private var fraction: Double {
        guard allowance > 0 else { return 0 }
        return max(0, min(1, consumed / allowance))
    }
    private var percent: Int {
        guard allowance > 0 else { return 0 }
        return max(0, Int((consumed / allowance * 100).rounded()))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: size * 0.095, lineCap: .round))
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Color.white, style: StrokeStyle(lineWidth: size * 0.095, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 2)
            VStack(spacing: 1) {
                Text("\(percent)%")
                    .font(.system(size: size * 0.22, weight: .bold))
                    .foregroundColor(.white)
                Text("目标进度")
                    .font(.system(size: size * 0.095, weight: .medium))
                    .foregroundColor(Color.white.opacity(0.88))
            }
        }
        .frame(width: size, height: size)
    }
}

private struct SwipeRowHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Custom left-swipe delete that works inside ScrollView. The hidden delete button is non-interactive
/// until the row is actually opened, so a plain tap on the right edge can never delete.
struct SwipeToDeleteRow<Content: View>: View {
    let actionWidth: CGFloat
    let onDelete: () -> Void
    let onTap: () -> Void
    let content: Content
    @State private var offset: CGFloat = 0
    @State private var open: Bool = false
    @State private var rowHeight: CGFloat = 0

    init(actionWidth: CGFloat = 88, onDelete: @escaping () -> Void, onTap: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.actionWidth = actionWidth
        self.onDelete = onDelete
        self.onTap = onTap
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: SwipeRowHeightKey.self, value: proxy.size.height)
                    }
                )
                .offset(x: offset)
                .contentShape(Rectangle())
                .onTapGesture {
                    if open { close() } else { onTap() }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let base: CGFloat = open ? -actionWidth : 0
                            offset = min(0, max(-actionWidth, base + value.translation.width))
                        }
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            let base: CGFloat = open ? -actionWidth : 0
                            let predicted = base + value.predictedEndTranslation.width
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                if predicted < -actionWidth * 0.42 {
                                    offset = -actionWidth
                                    open = true
                                } else {
                                    offset = 0
                                    open = false
                                }
                            }
                        }
                )

            // Only exists in the hierarchy while fully opened and sits on top of the row content.
            // This gives the exposed trailing strip a real, full-height hit target on iOS.
            if open {
                Button(action: {
                    close()
                    onDelete()
                }) {
                    Text("删除")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: actionWidth, height: max(rowHeight, 44))
                        .background(Theme.deleteRed)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .zIndex(10)
                .accessibilityLabel("删除")
            }
        }
        .onPreferenceChange(SwipeRowHeightKey.self) { measured in
            if measured > 0 && abs(measured - rowHeight) > 0.5 { rowHeight = measured }
        }
        .clipped()
        .frame(maxWidth: .infinity)
    }

    private func close() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            offset = 0
            open = false
        }
    }
}

struct ConfidencePanel: View {
    let result: AIFoodResult
    let isLabel: Bool
    let onRetake: () -> Void

    private var level: String { result.confidenceLevel }
    private var colors: (bg: Color, title: Color, body: Color) {
        switch level {
        case "high": return (Theme.confHighBg, Theme.confHighTitle, Theme.confHighBody)
        case "medium": return (Theme.confMidBg, Theme.confMidTitle, Theme.confMidBody)
        default: return (Theme.confLowBg, Theme.confLowTitle, Theme.confLowBody)
        }
    }
    private var title: String {
        if level == "high" { return isLabel ? "置信度：高 · 标签清晰" : "置信度：高" }
        if level == "medium" { return "置信度：中" }
        return "置信度：低"
    }
    private var bodyText: String {
        if level == "high" {
            if isLabel { return "读数以营养标签为准。" }
            let reason = result.confidenceReason.trimmingCharacters(in: .whitespacesAndNewlines)
            let tip = result.improveTip.trimmingCharacters(in: .whitespacesAndNewlines)
            if reason.isEmpty { return "识别结果较可靠。" }
            return reason + (tip.isEmpty ? "" : "\n" + tip)
        }
        var reason = result.confidenceReason.trimmingCharacters(in: .whitespacesAndNewlines)
        var tip = result.improveTip.trimmingCharacters(in: .whitespacesAndNewlines)
        if reason.isEmpty {
            reason = isLabel ? "标签模糊或信息不完整，读数存在不确定性。" : "食材、做法或份量不够清楚，热量为粗略估算。"
        }
        if tip.isEmpty {
            tip = isLabel ? "靠近并对焦能量行和每份规格，避开反光。" : "光线充足，拍全整份食物，可斜上方拍摄。"
        }
        return "原因：\(reason)\n建议：\(tip)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colors.title)
                Spacer()
                if level != "high" {
                    Button(action: onRetake) {
                        Text("重新拍")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.pinkDark)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.surface)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(bodyText)
                .font(.system(size: 12.5))
                .foregroundColor(colors.body)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.bg)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ShortToast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color.black.opacity(0.78))
            .clipShape(Capsule())
            .padding(.bottom, 14)
    }
}
