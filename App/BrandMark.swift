import SwiftUI

/// Two cut ink strokes and a square dot form the independent Moliu mark.
struct BrandMark: View {
    var color: Color = .indigo
    var body: some View {
        InkStrokes().fill(color)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

private struct InkStrokes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 100, y: rect.minY + rect.height * y / 100)
        }
        path.move(to: point(15, 76))
        path.addLine(to: point(43, 24))
        path.addLine(to: point(58, 24))
        path.addLine(to: point(30, 76))
        path.closeSubpath()
        path.move(to: point(40, 82))
        path.addLine(to: point(68, 30))
        path.addLine(to: point(83, 30))
        path.addLine(to: point(55, 82))
        path.closeSubpath()
        path.addRoundedRect(in: CGRect(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.1, width: rect.width * 0.12, height: rect.height * 0.12), cornerSize: CGSize(width: rect.width * 0.025, height: rect.height * 0.025))
        return path
    }
}
