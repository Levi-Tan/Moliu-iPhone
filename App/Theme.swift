import SwiftUI

enum Theme {
    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.48, green: 0.73, blue: 0.60, alpha: 1)
            : UIColor(red: 0.21, green: 0.48, blue: 0.36, alpha: 1)
    }
    static let green = Color(uiColor: accent)
    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.085, blue: 0.080, alpha: 1)
            : UIColor(red: 0.965, green: 0.969, blue: 0.955, alpha: 1)
    })
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let pageInset: CGFloat = 12
}
