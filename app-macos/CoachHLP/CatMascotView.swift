import SwiftUI

// Mascotte chat de Claudia (même SVG que l'icône de l'app et que la version web),
// rendue en PNG transparent dans Assets.xcassets/Mascotte.imageset.
struct CatMascotView: View {
    var size: CGFloat = 110

    var body: some View {
        Image("Mascotte")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

#Preview {
    CatMascotView()
}
