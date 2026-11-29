import SwiftUI

/// An original flowing leaf stroke; kept out of the note list and editor.
struct BrandMark: View {
    var color: Color = Theme.green
    var body: some View {
        FlowMark().fill(color).aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}
private struct FlowMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 100, y: rect.minY + rect.height * y / 100)
        }
        path.move(to: p(27, 72))
        path.addCurve(to: p(61, 24), control1: p(19, 48), control2: p(34, 25))
        path.addCurve(to: p(79, 20), control1: p(69, 24), control2: p(75, 24))
        path.addCurve(to: p(44, 76), control1: p(79, 53), control2: p(64, 74))
        path.addCurve(to: p(65, 35), control1: p(48, 59), control2: p(57, 44))
        path.addCurve(to: p(27, 72), control1: p(46, 43), control2: p(33, 57))
        path.closeSubpath()
        path.move(to: p(24, 82))
        path.addCurve(to: p(55, 44), control1: p(30, 65), control2: p(41, 52))
        path.addCurve(to: p(29, 84), control1: p(42, 59), control2: p(34, 74))
        path.closeSubpath()
        return path
    }
}
