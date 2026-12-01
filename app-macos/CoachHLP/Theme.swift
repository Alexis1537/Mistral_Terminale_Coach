import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255.0,
            green: Double((hex >> 8) & 0xff) / 255.0,
            blue: Double(hex & 0xff) / 255.0,
            opacity: alpha
        )
    }
}

enum AppTheme {
    static let bgTop = Color(hex: 0xefe9fb)
    static let bgMid = Color(hex: 0xf7e3f0)
    static let bgBottom = Color(hex: 0xfdf0e4)
    static let card = Color(hex: 0xfffdf8)
    static let ink = Color(hex: 0x2d2440)
    static let muted = Color(hex: 0x7a7264)
    static let accent = Color(hex: 0x8b5cf6)
    static let accentDark = Color(hex: 0x6d3fd4)
    static let accentSoft = Color(hex: 0xefedfc)
    static let ok = Color(hex: 0x6b8e4e)
    static let warn = Color(hex: 0xc2452f)
    static let warnSoft = Color(hex: 0xfdecea)
    static let line = Color(hex: 0xe9dcf9)
}

let confortFont: Font = {
    #if os(macOS)
    if let nsFont = NSFont(name: "Atkinson Hyperlegible", size: 19) {
        return Font(nsFont)
    }
    #else
    if let uiFont = UIFont(name: "Atkinson Hyperlegible", size: 19) {
        return Font(uiFont)
    }
    #endif
    return .system(size: 19)
}()

func appBodyFont(size: CGFloat) -> Font {
    #if os(macOS)
    if let nsFont = NSFont(name: "Atkinson Hyperlegible", size: size) {
        return Font(nsFont)
    }
    #else
    if let uiFont = UIFont(name: "Atkinson Hyperlegible", size: size) {
        return Font(uiFont)
    }
    #endif
    return .system(size: size)
}

func appDisplayFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    #if os(macOS)
    if let nsFont = NSFont(name: "Fredoka", size: size) {
        return Font(nsFont)
    }
    #else
    if let uiFont = UIFont(name: "Fredoka", size: size) {
        return Font(uiFont)
    }
    #endif
    return .system(size: size, weight: weight, design: .rounded)
}

extension View {
    func displayFont(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        font(appDisplayFont(size: size, weight: weight))
    }
}

struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .background(AppTheme.card)
            .cornerRadius(26)
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(AppTheme.line, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.06), radius: 10, y: 4)
            .padding(.bottom, 16)
    }
}

extension View {
    func card() -> some View {
        modifier(CardModifier())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent
    var dark: Color = AppTheme.accentDark
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .displayFont(15, .semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.center)
            .lineSpacing(0)
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(minHeight: 46)
            .background(Capsule().fill(color))
            .opacity(isEnabled ? 1.0 : 0.45)
            .shadow(color: dark.opacity(isEnabled ? 0.32 : 0.0), radius: 5, y: configuration.isPressed ? 1 : 4)
            .offset(y: configuration.isPressed ? 3 : 0)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .multilineTextAlignment(.center)
            .lineSpacing(0)
            .foregroundColor(color)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().stroke(color, lineWidth: 1.75))
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

struct DangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .multilineTextAlignment(.center)
            .lineSpacing(0)
            .foregroundColor(AppTheme.warn)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().stroke(AppTheme.warn, lineWidth: 1.75))
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

extension View {
    func primaryButton(_ color: Color = AppTheme.accent, dark: Color = AppTheme.accentDark) -> some View {
        buttonStyle(PrimaryButtonStyle(color: color, dark: dark))
    }

    func secondaryButton(_ color: Color = AppTheme.accent) -> some View {
        buttonStyle(SecondaryButtonStyle(color: color))
    }

    func dangerButton() -> some View {
        buttonStyle(DangerButtonStyle())
    }
}
