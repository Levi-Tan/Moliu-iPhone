import SwiftUI
import UIKit

/// A single native transform moves both adjacent pages; their layout never shrinks.
struct PushSurface<Content: View>: UIViewControllerRepresentable {
    var content: Content
    var extraHeight: CGFloat
    var lift: CGFloat
    var duration: TimeInterval
    var curve: Int

    func makeUIViewController(context: Context) -> PushController<Content> {
        PushController(content: content)
    }
    func updateUIViewController(_ controller: PushController<Content>, context: Context) {
        controller.view.tintColor = Theme.accent
        controller.host.view.tintColor = Theme.accent
        controller.host.rootView = content
        controller.extraHeight = extraHeight
        controller.view.setNeedsLayout()
        let target = CGAffineTransform(translationX: 0, y: -lift)
        guard controller.host.view.transform != target else { return }
        let options = UIView.AnimationOptions(rawValue: UInt(curve) << 16)
            .union([.beginFromCurrentState, .allowUserInteraction])
        UIView.animate(withDuration: duration, delay: 0, options: options) {
            controller.host.view.transform = target
        }
    }
}

final class PushController<Content: View>: UIViewController {
    let host: UIHostingController<Content>
    var extraHeight: CGFloat = 0
    init(content: Content) {
        host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.tintColor = Theme.accent
        host.view.tintColor = Theme.accent
        view.clipsToBounds = true
        host.view.backgroundColor = .clear
        host.view.clipsToBounds = false
        addChild(host); view.addSubview(host.view); host.didMove(toParent: self)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = CGSize(width: view.bounds.width, height: view.bounds.height + extraHeight)
        // Set bounds/center rather than frame: a transform may be animating already.
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.center = CGPoint(x: size.width / 2, y: size.height / 2)
    }
}
