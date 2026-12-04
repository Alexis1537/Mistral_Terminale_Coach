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

// MARK: - Micro-animations 21st.dev : boutons dynamiques, survol net (sans flou) et toasts animés (#64)

private struct InteractiveHoverShell<Content: View>: View {
    let isPressed: Bool
    let isEnabled: Bool
    let accent: Color
    let secondaryAccent: Color
    let cornerRadius: CGFloat
    let isFilled: Bool
    @ViewBuilder let content: (_ isHovered: Bool) -> Content

    @State private var isHovered = false
    @State private var shimmerPhase: CGFloat = -1.35

    var body: some View {
        let activeHover = isEnabled && isHovered
        content(activeHover)
            .overlay {
                if isEnabled {
                    GeometryReader { geo in
                        let w = max(geo.size.width, 40)
                        LinearGradient(
                            colors: [
                                .clear,
                                Color.white.opacity(isFilled ? 0.34 : 0.65),
                                secondaryAccent.opacity(isFilled ? 0.16 : 0.18),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: max(36, w * 0.42))
                        .rotationEffect(.degrees(18))
                        .offset(x: shimmerPhase * w)
                        .opacity(activeHover ? 1 : 0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                if activeHover {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [accent.opacity(0.9), secondaryAccent.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: isFilled ? 1.4 : 1.6
                        )
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: activeHover ? accent.opacity(isFilled ? 0.34 : 0.22) : .clear,
                radius: activeHover ? 12 : 0,
                y: activeHover ? 5 : 0
            )
            .offset(y: isPressed ? 1 : (activeHover ? -2 : 0))
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: activeHover)
            .animation(.spring(response: 0.14, dampingFraction: 0.8), value: isPressed)
            #if os(macOS)
            .onHover { hovering in
                guard isEnabled else {
                    if isHovered {
                        isHovered = false
                        NSCursor.pop()
                    }
                    return
                }
                if hovering != isHovered {
                    isHovered = hovering
                    if hovering {
                        NSCursor.pointingHand.push()
                        shimmerPhase = -1.35
                        withAnimation(.easeOut(duration: 0.52)) {
                            shimmerPhase = 1.45
                        }
                    } else {
                        NSCursor.pop()
                    }
                }
            }
            .onDisappear {
                if isHovered {
                    isHovered = false
                    NSCursor.pop()
                }
            }
            #endif
    }
}

struct PopPillModifier: ViewModifier {
    var accent: Color = AppTheme.accent
    var secondaryAccent: Color = Color(hex: 0xec4899)
    var cornerRadius: CGFloat = 999
    var isFilled: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        InteractiveHoverShell(
            isPressed: false,
            isEnabled: isEnabled,
            accent: accent,
            secondaryAccent: secondaryAccent,
            cornerRadius: cornerRadius,
            isFilled: isFilled
        ) { isHovered in
            content
                .overlay {
                    if isHovered && !isFilled {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(accent.opacity(0.06))
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}

struct PopRowModifier: ViewModifier {
    var accent: Color = AppTheme.accent
    var cornerRadius: CGFloat = 14
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isHovered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(accent.opacity(0.045))
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if isHovered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [accent.opacity(0.65), Color(hex: 0xec4899).opacity(0.45)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: 1.3
                        )
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: isHovered ? accent.opacity(0.14) : .clear, radius: isHovered ? 8 : 0, y: isHovered ? 3 : 0)
            .offset(y: isHovered ? -1 : 0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
            #if os(macOS)
            .onHover { hovering in
                if hovering != isHovered {
                    isHovered = hovering
                    if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
            }
            .onDisappear {
                if isHovered {
                    isHovered = false
                    NSCursor.pop()
                }
            }
            #endif
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent
    var dark: Color = AppTheme.accentDark
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        InteractiveHoverShell(
            isPressed: configuration.isPressed,
            isEnabled: isEnabled,
            accent: color,
            secondaryAccent: Color(hex: 0xec4899),
            cornerRadius: 999,
            isFilled: true
        ) { isHovered in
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
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: isHovered ? [color, Color(hex: 0xa855f7)] : [color, color],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .opacity(isEnabled ? 1.0 : 0.45)
                .shadow(color: dark.opacity(isEnabled ? 0.28 : 0.0), radius: 5, y: configuration.isPressed ? 1 : 4)
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        InteractiveHoverShell(
            isPressed: configuration.isPressed,
            isEnabled: isEnabled,
            accent: color,
            secondaryAccent: Color(hex: 0xec4899),
            cornerRadius: 999,
            isFilled: false
        ) { isHovered in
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
                .background(Capsule().fill(isHovered ? color.opacity(0.08) : Color.white))
                .overlay(Capsule().stroke(color.opacity(isHovered ? 0.95 : 0.75), lineWidth: 1.75))
                .opacity(isEnabled ? 1.0 : 0.45)
        }
    }
}

struct DangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        InteractiveHoverShell(
            isPressed: configuration.isPressed,
            isEnabled: isEnabled,
            accent: AppTheme.warn,
            secondaryAccent: Color(hex: 0xf97316),
            cornerRadius: 999,
            isFilled: false
        ) { isHovered in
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
                .background(Capsule().fill(isHovered ? AppTheme.warnSoft : Color.white))
                .overlay(Capsule().stroke(AppTheme.warn, lineWidth: 1.75))
                .opacity(isEnabled ? 1.0 : 0.45)
        }
    }
}

/// Toast flottant animé (style 21st.dev / Sonner) avec icône bondissante et barre de durée (#64).
struct ToastBannerView: View {
    let toast: AppToast
    let onDismiss: () -> Void

    @State private var progress: CGFloat = 1.0

    private var accentColor: Color {
        switch toast.style {
        case .success: return Color(hex: 0x16a34a)
        case .accent: return AppTheme.accent
        case .info: return Color(hex: 0x6366f1)
        case .warning: return Color(hex: 0xd97706)
        }
    }

    private var secondaryColor: Color {
        switch toast.style {
        case .success: return Color(hex: 0x10b981)
        case .accent: return Color(hex: 0xec4899)
        case .info: return AppTheme.accent
        case .warning: return Color(hex: 0xf59e0b)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.18), secondaryColor.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: toast.icon)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [accentColor, secondaryColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .symbolEffect(.bounce, value: toast.id)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(toast.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(AppTheme.ink)
                        .lineLimit(1)
                    if let subtitle = toast.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(AppTheme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(AppTheme.muted)
                        .frame(width: 22, height: 22)
                        .background(AppTheme.accentSoft.opacity(0.6))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Fermer")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.clear
                    LinearGradient(
                        colors: [accentColor, secondaryColor],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(0, geo.size.width * progress))
                }
            }
            .frame(height: 3)
        }
        .frame(minWidth: 280, maxWidth: 420)
        .background(AppTheme.card.opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [accentColor.opacity(0.45), secondaryColor.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: AppTheme.accentDark.opacity(0.18), radius: 22, y: 10)
        .onAppear {
            progress = 1.0
            withAnimation(.linear(duration: toast.duration)) {
                progress = 0.0
            }
        }
    }
}

/// Switch coulissant animé style 21st.dev (piste douce + pilule dégradée qui glisse via `matchedGeometryEffect`,
/// texte 100 % net sans scale/3D, curseur pointeur au survol macOS — #72).
struct SlidingPillOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    let icon: String?
    let gradient: [Color]

    var id: Value { value }

    init(
        value: Value,
        label: String,
        icon: String? = nil,
        gradient: [Color] = [AppTheme.accent, Color(hex: 0xec4899)]
    ) {
        self.value = value
        self.label = label
        self.icon = icon
        self.gradient = gradient
    }
}

struct SlidingPillSwitch<Value: Hashable>: View {
    let options: [SlidingPillOption<Value>]
    @Binding var selection: Value
    var compact: Bool = false
    var onSelect: ((Value) -> Void)? = nil

    @Namespace private var thumbNamespace
    @State private var hoveredValue: Value? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                let isHovered = hoveredValue == option.value
                Button {
                    guard selection != option.value else { return }
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        selection = option.value
                    }
                    onSelect?(option.value)
                } label: {
                    HStack(spacing: compact ? 5 : 6) {
                        if let icon = option.icon {
                            Image(systemName: icon)
                                .font(.system(size: compact ? 11 : 12, weight: .bold))
                        }
                        Text(option.label)
                            .font(.system(size: compact ? 12 : 12.5, weight: isSelected ? .bold : .semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(isSelected ? .white : (isHovered ? AppTheme.ink : AppTheme.ink.opacity(0.68)))
                    .padding(.horizontal, compact ? 11 : 13)
                    .padding(.vertical, compact ? 5.5 : 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: option.gradient,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                                )
                                .shadow(color: (option.gradient.first ?? AppTheme.accent).opacity(0.32), radius: 7, y: 2)
                                .matchedGeometryEffect(id: "slidingPillThumb", in: thumbNamespace)
                        } else if isHovered {
                            Capsule()
                                .fill(Color.white.opacity(0.65))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                #if os(macOS)
                .onHover { hovering in
                    if hovering {
                        if hoveredValue != option.value {
                            hoveredValue = option.value
                            NSCursor.pointingHand.push()
                        }
                    } else if hoveredValue == option.value {
                        hoveredValue = nil
                        NSCursor.pop()
                    }
                }
                .onDisappear {
                    if hoveredValue == option.value {
                        hoveredValue = nil
                        NSCursor.pop()
                    }
                }
                #endif
            }
        }
        .padding(3.5)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.86))
                .overlay(
                    Capsule()
                        .fill(AppTheme.accentSoft.opacity(0.42))
                )
        )
        .overlay(
            Capsule()
                .strokeBorder(AppTheme.accent.opacity(0.20), lineWidth: 1)
        )
        .shadow(color: AppTheme.accentDark.opacity(0.08), radius: 6, y: 2)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Pastille compacte de matière (`HLP` violet / `Philo` indigo-bleu) pour identifier chaque élément (#72).
struct SubjectBadgePill: View {
    let subject: BacSubject

    var body: some View {
        Text(subject.shortBadge)
            .font(.system(size: 9.5, weight: .heavy))
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(subject == .philo ? Color(hex: 0xe0e7ff) : AppTheme.accentSoft)
            .foregroundColor(subject == .philo ? Color(hex: 0x3730a3) : AppTheme.accentDark)
            .clipShape(Capsule())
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

    func popPill(accent: Color = AppTheme.accent, secondaryAccent: Color = Color(hex: 0xec4899), cornerRadius: CGFloat = 999, isFilled: Bool = false) -> some View {
        modifier(PopPillModifier(accent: accent, secondaryAccent: secondaryAccent, cornerRadius: cornerRadius, isFilled: isFilled))
    }

    func popRow(accent: Color = AppTheme.accent, cornerRadius: CGFloat = 14) -> some View {
        modifier(PopRowModifier(accent: accent, cornerRadius: cornerRadius))
    }
}
