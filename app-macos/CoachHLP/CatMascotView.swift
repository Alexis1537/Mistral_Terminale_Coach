import SwiftUI

struct CatMascotView: View {
    var size: CGFloat = 110

    var body: some View {
        ZStack {
            let gris = Color(hex: 0xb7bbc4)
            let grisFonce = Color(hex: 0x9aa0ab)
            let tete = Color(hex: 0xc2c6ce)
            let ambre = Color(hex: 0xf2b134)
            let rose = Color(hex: 0xf7a8c0)
            let noir = Color(hex: 0x2e2a33)

            Path { p in
                p.move(to: CGPoint(x: 82, y: 92))
                p.addQuadCurve(to: CGPoint(x: 104, y: 84), control: CGPoint(x: 102, y: 100))
            }
            .stroke(grisFonce, style: StrokeStyle(lineWidth: 8, lineCap: .round))

            Ellipse()
                .fill(gris)
                .frame(width: 70, height: 48)
                .offset(y: 36)

            Path { p in
                p.move(to: CGPoint(x: 32, y: 30))
                p.addLine(to: CGPoint(x: 25, y: 4))
                p.addLine(to: CGPoint(x: 50, y: 18))
                p.closeSubpath()
            }
            .fill(gris)
            Path { p in
                p.move(to: CGPoint(x: 88, y: 30))
                p.addLine(to: CGPoint(x: 95, y: 4))
                p.addLine(to: CGPoint(x: 70, y: 18))
                p.closeSubpath()
            }
            .fill(gris)
            Path { p in
                p.move(to: CGPoint(x: 35, y: 25))
                p.addLine(to: CGPoint(x: 31, y: 11))
                p.addLine(to: CGPoint(x: 45, y: 19))
                p.closeSubpath()
            }
            .fill(Color(hex: 0xf6b8c9))
            Path { p in
                p.move(to: CGPoint(x: 85, y: 25))
                p.addLine(to: CGPoint(x: 89, y: 11))
                p.addLine(to: CGPoint(x: 75, y: 19))
                p.closeSubpath()
            }
            .fill(Color(hex: 0xf6b8c9))

            Circle()
                .fill(tete)
                .frame(width: 66, height: 66)

            Ellipse().fill(ambre).frame(width: 13, height: 16).offset(x: -13, y: -2)
            Ellipse().fill(ambre).frame(width: 13, height: 16).offset(x: 13, y: -2)
            Circle().fill(noir).frame(width: 6.5, height: 6.5).offset(x: -13, y: 0)
            Circle().fill(noir).frame(width: 6.5, height: 6.5).offset(x: 13, y: 0)
            Circle().fill(.white).frame(width: 3, height: 3).offset(x: -15, y: -4)
            Circle().fill(.white).frame(width: 3, height: 3).offset(x: 11, y: -4)

            Ellipse().fill(rose.opacity(0.75)).frame(width: 9, height: 6).offset(x: -22, y: 10)
            Ellipse().fill(rose.opacity(0.75)).frame(width: 9, height: 6).offset(x: 22, y: 10)

            Path { p in
                p.move(to: CGPoint(x: 56, y: 8))
                p.addLine(to: CGPoint(x: 60, y: 12))
                p.addLine(to: CGPoint(x: 64, y: 8))
                p.closeSubpath()
            }
            .fill(Color(hex: 0xf28ba8))

            Path { p in
                p.move(to: CGPoint(x: 44, y: 10))
                p.addLine(to: CGPoint(x: 28, y: 7))
                p.move(to: CGPoint(x: 44, y: 14))
                p.addLine(to: CGPoint(x: 28, y: 15))
                p.move(to: CGPoint(x: 76, y: 10))
                p.addLine(to: CGPoint(x: 92, y: 7))
                p.move(to: CGPoint(x: 76, y: 14))
                p.addLine(to: CGPoint(x: 92, y: 15))
            }
            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

            Path { p in
                p.move(to: CGPoint(x: 42, y: 34))
                p.addQuadCurve(to: CGPoint(x: 60, y: 42), control: CGPoint(x: 50, y: 42))
                p.addQuadCurve(to: CGPoint(x: 78, y: 34), control: CGPoint(x: 70, y: 42))
            }
            .stroke(Color(hex: 0x7a6f7d), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            Path { p in
                p.move(to: CGPoint(x: 40, y: 46))
                p.addQuadCurve(to: CGPoint(x: 60, y: 54), control: CGPoint(x: 50, y: 54))
                p.addLine(to: CGPoint(x: 58, y: 58))
                p.addQuadCurve(to: CGPoint(x: 44, y: 52), control: CGPoint(x: 46, y: 56))
                p.closeSubpath()
            }
            .fill(Color(hex: 0xa78bfa))
            Circle().fill(Color(hex: 0xf5c542)).frame(width: 7, height: 7).offset(y: 52)
        }
        .frame(width: size, height: size + 20)
    }
}

#Preview {
    CatMascotView()
}
