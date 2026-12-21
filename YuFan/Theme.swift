import SwiftUI
import UIKit

extension UIColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(rgb & 0xFF) / 255.0,
                  alpha: alpha)
    }
}

/// Semantic palette. Light values match Android v1.16; dark values use the deep plum / wine palette.
enum Theme {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let bg = adaptive(0xFFF5F8, 0x170F16)
    static let ink = adaptive(0x472B3C, 0xF7EAF2)
    static let sub = adaptive(0x9B7B8E, 0xBBA3B2)
    static let pink = adaptive(0xFF5C9A, 0xFF62A8)
    static let pinkDark = adaptive(0xE23F80, 0xFF8DC2)
    static let pinkLight = adaptive(0xFFE3EF, 0x47283C)
    static let pinkPale = adaptive(0xFFF0F6, 0x34202D)
    static let surface = adaptive(0xFFFFFF, 0x2B1C27)
    static let inputBg = adaptive(0xFFFBFD, 0x221621)
    static let softBg = adaptive(0xFFF7FA, 0x32202D)
    static let previewBg = adaptive(0xFFF5F9, 0x301E2B)
    static let readonlyBg = adaptive(0xFFF5F8, 0x251823)
    static let border = adaptive(0xFFD0E1, 0x5A364C)
    static let borderStrong = adaptive(0xFFB7D2, 0x804B68)
    static let borderSoft = adaptive(0xFFE0EB, 0x4A2E40)
    static let borderDisabled = adaptive(0xFFD8E6, 0x4B2D41)
    static let label = adaptive(0x805C72, 0xD9BCCD)
    static let textHint = adaptive(0xA57F95, 0xC2A7B7)
    static let hint = adaptive(0xC2A6B6, 0x90798A)
    static let disabledText = adaptive(0xC3A8B8, 0x91798A)
    static let emptyText = adaptive(0xB99AAA, 0x9F8797)
    static let noteText = adaptive(0xB295A5, 0xA9909F)
    static let badgeBg = adaptive(0xFBE6F0, 0x45283B)
    static let warmStart = adaptive(0xFFEAF3, 0x392231)
    static let warmEnd = adaptive(0xFFD6E6, 0x47283A)
    static let recStart = adaptive(0xFFF4F9, 0x301E2B)
    static let recEnd = adaptive(0xFFE5F0, 0x3D2434)
    static let exPreviewStart = adaptive(0xFFEDF5, 0x321F2E)
    static let exPreviewEnd = adaptive(0xFFDCEA, 0x42283A)

    static let confHighBg = adaptive(0xEAF8F0, 0x1F3A2F)
    static let confHighTitle = adaptive(0x278B5A, 0x7BE0AE)
    static let confHighBody = adaptive(0x3F735B, 0xB9DCCC)
    static let confMidBg = adaptive(0xFFF6E4, 0x3D2F19)
    static let confMidTitle = adaptive(0xB5761D, 0xFFD07A)
    static let confMidBody = adaptive(0x8A6A3B, 0xE6C999)
    static let confLowBg = adaptive(0xFFECEF, 0x3F2029)
    static let confLowTitle = adaptive(0xC43F57, 0xFF92A6)
    static let confLowBody = adaptive(0x9B4A59, 0xE9B6C0)

    static let primaryStart = Color(rgb: 0xFF4B93)
    static let primaryEnd = Color(rgb: 0xFF86B5)
    static let summaryStart = Color(rgb: 0xFF6EA8)
    static let summaryEnd = Color(rgb: 0xFF9EC5)
    static let weightEnd = Color(rgb: 0xFFA8C9)
    static let accentStart = Color(rgb: 0xFF5B9A)
    static let accentEnd = Color(rgb: 0xFF82B2)
    static let deleteRed = Color(rgb: 0xF23D62)
    static let white = Color.white
}

extension Color {
    init(rgb: Int, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255.0,
                  green: Double((rgb >> 8) & 0xFF) / 255.0,
                  blue: Double(rgb & 0xFF) / 255.0,
                  opacity: alpha)
    }
}

extension View {
    func cardSurface(radius: CGFloat = 26, padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
    }

    func themedInput(enabled: Bool = true) -> some View {
        self.font(.system(size: 15))
            .foregroundColor(Theme.ink)
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(enabled ? Theme.inputBg : Theme.readonlyBg)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(enabled ? Theme.border : Theme.borderDisabled, lineWidth: 1.4))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct PrimaryButton: View {
    let title: String
    var height: CGFloat = 52
    var fontSize: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd],
                                           startPoint: .leading, endPoint: .trailing))
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct OutlineButton: View {
    let title: String
    var height: CGFloat = 46
    var color: Color = Theme.pinkDark
    var borderColor: Color = Theme.borderStrong
    var fill: Color = Theme.softBg
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(fill)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(borderColor, lineWidth: 1.3))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct FieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(Theme.label)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CheckRow: View {
    let title: String
    let isOn: Bool
    var enabled: Bool = true
    let toggle: () -> Void

    var body: some View {
        Button(action: { if enabled { toggle() } }) {
            HStack(spacing: 9) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundColor(enabled ? Theme.pinkDark : Theme.disabledText)
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(enabled ? Theme.label : Theme.disabledText)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct MessageAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct LoadingOverlay: View {
    let title: String
    let subtitle: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(spacing: 10) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: Theme.pinkDark))
                    .scaleEffect(1.25)
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.ink)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.sub)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 24)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

extension View {
    func keyboardDoneToolbar() -> some View {
        self.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
                    .foregroundColor(Theme.pinkDark)
            }
        }
    }
}
