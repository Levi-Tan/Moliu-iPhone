import SwiftUI
import UIKit

/// Drives the bottom floating composer card expanding directly from the capture bar
/// and shrinking back in sync with keyboard dismissal.
@MainActor final class ComposerMotion: ObservableObject {
    @Published private(set) var mounted = false
    @Published private(set) var presented = false
    @Published private(set) var closing = false
    @Published private(set) var keyboardHeight: CGFloat = 0
    private var lastKeyboardDuration: TimeInterval = 0.25
    private var transition = UUID()
    private var completionTask: Task<Void, Never>?

    func open() {
        completionTask?.cancel()
        transition = UUID()
        let current = transition
        closing = false
        if !mounted {
            presented = false
            mounted = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.transition == current, !self.closing else { return }
                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                    self.presented = true
                }
            }
        } else {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                presented = true
            }
        }
    }

    func close() {
        guard mounted, !closing else { return }
        closing = true
        // A connected hardware keyboard, or an already dismissed software keyboard.
        if keyboardHeight < 1 {
            let animation = Animation.easeInOut(duration: 0.24)
            finishClosing(animation: animation)
            let current = transition
            completionTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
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
        let curve = (info[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 0
        let animation = Self.animation(duration: duration, curve: curve)
        if closing && height < 1 {
            finishClosing(animation: animation)
        } else {
            withAnimation(animation) {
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
        let d = max(0.18, duration)
        switch curve {
        case 1: return .easeIn(duration: d)
        case 2: return .easeOut(duration: d)
        case 3: return .linear(duration: d)
        default: return .easeInOut(duration: d)
        }
    }
}
