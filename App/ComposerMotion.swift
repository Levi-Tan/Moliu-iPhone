import SwiftUI
import UIKit

/// Drives the bottom floating composer card expanding directly from the capture bar
/// and moving on the exact same spring curve as the iOS keyboard so the keyboard
/// never overtakes or clips the card.
@MainActor final class ComposerMotion: ObservableObject {
    @Published private(set) var mounted = false
    @Published private(set) var presented = false
    @Published private(set) var closing = false
    @Published private(set) var keyboardHeight: CGFloat = 0
    private var lastKeyboardDuration: TimeInterval = 0.25
    private var transition = UUID()
    private var completionTask: Task<Void, Never>?

    /// Matches UIKit's private keyboard curve (rawValue 7) closely so open & close stay locked.
    private static let keyboardSpring = Animation.interpolatingSpring(mass: 3, stiffness: 1000, damping: 500)

    func open() {
        completionTask?.cancel()
        transition = UUID()
        let current = transition
        closing = false
        if !mounted {
            presented = false
            mounted = true
            // Fallback for hardware keyboard when keyboardWillChangeFrame will not fire.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.transition == current, !self.closing, !self.presented else { return }
                withAnimation(Self.keyboardSpring) {
                    self.presented = true
                }
            }
        } else {
            withAnimation(Self.keyboardSpring) {
                presented = true
            }
        }
    }

    func close() {
        guard mounted, !closing else { return }
        closing = true
        // A connected hardware keyboard, or an already dismissed software keyboard.
        if keyboardHeight < 1 {
            finishClosing(animation: Self.keyboardSpring)
            let current = transition
            completionTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled, let self, self.transition == current else { return }
                self.keyboardHidden()
            }
        }
        // Otherwise ComposerView resigns focus and keyboardWillChangeFrame supplies timing.
    }

    func keyboardChanged(_ event: Notification, container: CGRect) {
        guard mounted else { return }
        guard let info = event.userInfo,
              let frame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let overlap = container.intersection(frame)
        let height = overlap.isNull ? 0 : max(0, overlap.height)
        let reportedDuration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? lastKeyboardDuration
        if reportedDuration > 0 { lastKeyboardDuration = reportedDuration }
        let duration = closing && reportedDuration == 0 ? lastKeyboardDuration : reportedDuration
        let curve = (info[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 7
        let animation = Self.animation(duration: duration, curve: curve)
        if closing && height < 1 {
            finishClosing(animation: animation)
        } else {
            withAnimation(animation) {
                if !closing { presented = true }
                keyboardHeight = height
            }
        }
    }

    func keyboardHidden() {
        guard closing else { return }
        mounted = false
        closing = false
        keyboardHeight = 0
        presented = false
    }

    private func finishClosing(animation: Animation) {
        withAnimation(animation) {
            keyboardHeight = 0
            presented = false
        }
    }

    private static func animation(duration: TimeInterval, curve: Int) -> Animation {
        if curve == 7 { return keyboardSpring }
        let d = max(0.18, duration)
        switch curve {
        case 1: return .easeIn(duration: d)
        case 2: return .easeOut(duration: d)
        case 3: return .linear(duration: d)
        default: return keyboardSpring
        }
    }
}
