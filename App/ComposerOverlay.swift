import SwiftUI
import UIKit

/// Native UIKit overlay that drives the floating composer card and keyboard
/// in a single locked 120Hz animation transaction, plus 1:1 pan-to-fullscreen/dismiss.
struct ComposerOverlay<Content: View>: UIViewControllerRepresentable {
    var presented: Bool
    var onDismissed: () -> Void
    var content: (_ fullScreen: Bool, _ close: @escaping () -> Void) -> Content

    func makeUIViewController(context: Context) -> ComposerOverlayController<Content> {
        ComposerOverlayController(onDismissed: onDismissed, contentBuilder: content)
    }

    func updateUIViewController(_ controller: ComposerOverlayController<Content>, context: Context) {
        controller.onDismissed = onDismissed
        controller.contentBuilder = content
        controller.refreshRootView()
        if presented {
            controller.presentIfNeeded()
        } else {
            controller.dismissIfNeeded()
        }
    }
}

final class ComposerOverlayController<Content: View>: UIViewController, UIGestureRecognizerDelegate {
    var onDismissed: () -> Void
    var contentBuilder: (_ fullScreen: Bool, _ close: @escaping () -> Void) -> Content

    private let scrim = UIView()
    private let card = UIView()
    private var host: UIHostingController<Content>!

    private var cardBottom: NSLayoutConstraint!
    private var cardLeading: NSLayoutConstraint!
    private var cardTrailing: NSLayoutConstraint!
    private var cardHeight: NSLayoutConstraint!

    private let compactHeight: CGFloat = 244
    private var keyboardHeight: CGFloat = 0
    private var isFullScreen = false
    private var isPresented = false
    private var isDismissing = false
    private var hasEntered = false
    private var panStartHeight: CGFloat = 244

    init(onDismissed: @escaping () -> Void,
         contentBuilder: @escaping (_ fullScreen: Bool, _ close: @escaping () -> Void) -> Content) {
        self.onDismissed = onDismissed
        self.contentBuilder = contentBuilder
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.tintColor = Theme.accent

        scrim.backgroundColor = UIColor.black.withAlphaComponent(0.40)
        scrim.alpha = 0
        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleScrimTap)))
        view.addSubview(scrim)
        NSLayoutConstraint.activate([
            scrim.topAnchor.constraint(equalTo: view.topAnchor),
            scrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.75
        card.layer.borderColor = UIColor.label.withAlphaComponent(0.08).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.16
        card.layer.shadowRadius = 20
        card.layer.shadowOffset = CGSize(width: 0, height: 8)
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        host = UIHostingController(rootView: buildRoot())
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.tintColor = Theme.accent
        host.view.layer.cornerRadius = 20
        host.view.layer.cornerCurve = .continuous
        host.view.clipsToBounds = true
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        card.addSubview(host.view)
        host.didMove(toParent: self)

        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: card.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])

        cardLeading = card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Theme.pageInset)
        cardTrailing = card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Theme.pageInset)
        cardHeight = card.heightAnchor.constraint(equalToConstant: compactHeight)
        cardBottom = card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: compactHeight + 40)
        NSLayoutConstraint.activate([cardLeading, cardTrailing, cardHeight, cardBottom])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        card.addGestureRecognizer(pan)

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    private func buildRoot() -> Content {
        contentBuilder(isFullScreen) { [weak self] in
            self?.dismissIfNeeded()
        }
    }

    func refreshRootView() {
        guard isViewLoaded else { return }
        host.rootView = buildRoot()
    }

    func presentIfNeeded() {
        guard !isPresented else { return }
        isPresented = true
        isDismissing = false
        hasEntered = false
        view.layoutIfNeeded()
        // Fallback if a hardware keyboard is attached and keyboardWillChangeFrame does not fire.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.isPresented, !self.isDismissing, !self.hasEntered else { return }
            self.animateToRest(duration: 0.30, curveRaw: 7)
        }
    }

    func dismissIfNeeded() {
        guard isPresented, !isDismissing else { return }
        isDismissing = true
        let hadKeyboard = keyboardHeight > 1
        view.endEditing(true)
        if !hadKeyboard {
            animateOut(duration: 0.24, curveRaw: 7)
        }
    }

    @objc private func handleScrimTap() {
        dismissIfNeeded()
    }

    private func maxFullHeight() -> CGFloat {
        let topSafe = view.safeAreaInsets.top
        return max(compactHeight + 80, view.bounds.height - keyboardHeight - topSafe - 8)
    }

    private func targetBottomConstant() -> CGFloat {
        if isFullScreen {
            return -keyboardHeight
        }
        return -max(12 + view.safeAreaInsets.bottom, keyboardHeight + 10)
    }

    private func animateToRest(duration: TimeInterval, curveRaw: Int) {
        hasEntered = true
        cardLeading.constant = isFullScreen ? 0 : Theme.pageInset
        cardTrailing.constant = isFullScreen ? 0 : -Theme.pageInset
        cardHeight.constant = isFullScreen ? maxFullHeight() : compactHeight
        cardBottom.constant = targetBottomConstant()
        let corner: CGFloat = isFullScreen ? 16 : 20
        let options = UIView.AnimationOptions(rawValue: UInt(curveRaw) << 16)
            .union([.beginFromCurrentState, .allowUserInteraction])
        UIView.animate(withDuration: duration, delay: 0, options: options) {
            self.scrim.alpha = 1
            self.card.layer.cornerRadius = corner
            self.host.view.layer.cornerRadius = corner
            self.card.transform = .identity
            self.view.layoutIfNeeded()
        }
    }

    private func animateOut(duration: TimeInterval, curveRaw: Int) {
        cardBottom.constant = cardHeight.constant + 40
        let options = UIView.AnimationOptions(rawValue: UInt(curveRaw) << 16)
            .union([.beginFromCurrentState])
        UIView.animate(withDuration: duration, delay: 0, options: options) {
            self.scrim.alpha = 0
            self.card.transform = .identity
            self.view.layoutIfNeeded()
        } completion: { [weak self] _ in
            guard let self, self.isDismissing else { return }
            self.isPresented = false
            self.isDismissing = false
            self.isFullScreen = false
            self.onDismissed()
        }
    }

    @objc private func keyboardWillChange(_ note: Notification) {
        guard isPresented,
              let info = note.userInfo,
              let endFrame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let converted = view.convert(endFrame, from: nil)
        let overlap = view.bounds.intersection(converted)
        let nextHeight = overlap.isNull ? 0 : max(0, overlap.height)
        let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        let curve = (info[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 7
        keyboardHeight = nextHeight
        if isDismissing && nextHeight < 1 {
            animateOut(duration: max(0.22, duration), curveRaw: curve)
        } else if !isDismissing {
            animateToRest(duration: max(0.22, duration), curveRaw: curve)
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view)
        let velocity = gesture.velocity(in: view)
        let full = maxFullHeight()

        switch gesture.state {
        case .began:
            panStartHeight = cardHeight.constant
        case .changed:
            if translation.y < 0 && !isFullScreen {
                // Dragging up: smoothly expand card height 1:1 with finger.
                let next = min(full, max(compactHeight, panStartHeight - translation.y))
                cardHeight.constant = next
                let progress = min(1, max(0, (next - compactHeight) / max(1, full - compactHeight)))
                let inset = Theme.pageInset * (1 - progress)
                cardLeading.constant = inset
                cardTrailing.constant = -inset
                view.layoutIfNeeded()
            } else if translation.y > 0 {
                if isFullScreen {
                    let next = max(compactHeight, min(full, panStartHeight - translation.y))
                    cardHeight.constant = next
                    let progress = min(1, max(0, (next - compactHeight) / max(1, full - compactHeight)))
                    let inset = Theme.pageInset * (1 - progress)
                    cardLeading.constant = inset
                    cardTrailing.constant = -inset
                    view.layoutIfNeeded()
                } else {
                    card.transform = CGAffineTransform(translationX: 0, y: translation.y)
                }
            }
        case .ended, .cancelled:
            if !isFullScreen {
                if translation.y < -56 || velocity.y < -500 {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isFullScreen = true
                    refreshRootView()
                    animateSpringToRest()
                } else if translation.y > 64 || velocity.y > 600 {
                    dismissIfNeeded()
                } else {
                    animateSpringToRest()
                }
            } else {
                if translation.y > 70 || velocity.y > 500 {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    isFullScreen = false
                    refreshRootView()
                    animateSpringToRest()
                } else {
                    animateSpringToRest()
                }
            }
        default:
            break
        }
    }

    private func animateSpringToRest() {
        cardLeading.constant = isFullScreen ? 0 : Theme.pageInset
        cardTrailing.constant = isFullScreen ? 0 : -Theme.pageInset
        cardHeight.constant = isFullScreen ? maxFullHeight() : compactHeight
        cardBottom.constant = targetBottomConstant()
        let corner: CGFloat = isFullScreen ? 16 : 20
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.3,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.card.layer.cornerRadius = corner
            self.host.view.layer.cornerRadius = corner
            self.card.transform = .identity
            self.view.layoutIfNeeded()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Allow vertical dragging when the touch starts near the top grabber/header,
        // without blocking text scrolling inside UITextView.
        let location = gestureRecognizer.location(in: card)
        return location.y < 64
    }
}
