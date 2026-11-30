import SwiftUI

/// Récompense de fin de bloc (F12, issue #14) : des croquettes tombent doucement
/// vers le chat, avec une phrase encourageante et un bouton pour revenir à
/// l'onglet Session. Design kawaii v3 : pilules violettes, cibles ≥ 44 px,
/// aucun émoji. L'animation est douce, jouée une seule fois, et se désactive
/// dans les réglages (accessibilité).
struct RewardView: View {
    var message: String
    var onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var croquettesArrivees = false

    /// Positions finales des croquettes, au-dessus et autour de la tête du chat.
    private static let croquettes: [(x: CGFloat, y: CGFloat)] = [
        (-92, -86), (-64, -124), (-34, -72), (0, -132), (34, -76), (64, -120), (92, -90)
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                Text("Bloc terminé !")
                    .displayFont(28, .bold)
                    .foregroundColor(AppTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                ZStack {
                    ForEach(Array(Self.croquettes.enumerated()), id: \.offset) { index, position in
                        CroquetteView()
                            .offset(x: position.x, y: croquettesArrivees ? position.y : position.y - 170)
                            .opacity(croquettesArrivees ? 1 : 0)
                            .animation(
                                reduceMotion ? nil : .easeOut(duration: 0.9).delay(Double(index) * 0.06),
                                value: croquettesArrivees
                            )
                    }
                    // Même taille que la mascotte de l'onglet Session (84), agrandie
                    // d'un bloc pour la fête : le dessin reste identique.
                    CatMascotView(size: 84)
                        .scaleEffect(1.5)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Mascotte du coach")
                        .accessibilityIdentifier("recompense.mascotte")
                }
                .frame(height: 260)

                Text(message)
                    .font(.system(size: 19, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundColor(AppTheme.ink)

                Button("Retour à la session") { onClose() }
                    .primaryButton()
                    .accessibilityIdentifier("recompense.fermer")

                Text("Cette animation se désactive dans Réglages, si tu préfères.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 460)
            .background(AppTheme.card)
            .cornerRadius(26)
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(AppTheme.line, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.18), radius: 20, y: 8)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { croquettesArrivees = true }
        #if os(macOS)
        .onExitCommand { onClose() }
        #endif
    }
}

/// Une croquette kawaii : petit biscuit doré, dessiné (aucun émoji).
private struct CroquetteView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(hex: 0xe9bd82), Color(hex: 0xc98a4b)],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: 24, height: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color(hex: 0xa9713a).opacity(0.5), lineWidth: 1)
                )
            Circle().fill(Color.white.opacity(0.45)).frame(width: 5, height: 5).offset(x: -5, y: -3)
            Circle().fill(Color(hex: 0x9c6b34).opacity(0.45)).frame(width: 4, height: 4).offset(x: 5, y: 3)
        }
        .rotationEffect(.degrees(-12))
        .accessibilityHidden(true)
    }
}

#Preview {
    RewardView(message: RewardState.messages[0]) {}
}
