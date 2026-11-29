import SwiftUI

/// A rounded memo frame with two short writing strokes.
struct BrandMark: View {
    var color: Color = Theme.green
    var body: some View {
        MemoFrame().fill(color, style: FillStyle(eoFill: true))
            .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}
private struct MemoFrame: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) {
            path.addRoundedRect(in: CGRect(x: rect.minX + rect.width * x / 100,
                                          y: rect.minY + rect.height * y / 100,
                                          width: rect.width * width / 100,
                                          height: rect.height * height / 100),
                                cornerSize: CGSize(width: rect.width * radius / 100, height: rect.height * radius / 100))
        }
        box(21, 20, 58, 60, 14)
        box(27, 26, 46, 48, 8)
        box(36, 40, 28, 6, 3)
        box(36, 54, 20, 6, 3)
        return path
    }
}
