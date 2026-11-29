import SwiftUI
import UIKit

/// Drives the floating composer card with a single GPU-friendly spring curve
/// so open and close stay fluid at 120Hz without double-kicking or UITextView frame thrashing.
@MainActor final class ComposerMotion: ObservableObject {
    @Published private(set) var mounted = false
    @Published private(set) var presented = false
    @Published private(set) var closing = false
    @Published private(set) var keyboardHeight: CGFloat = 0
    private var lastKeyboardDuration: TimeInterval = 0.28
    private var transition = UUID()
    private var completionTask: Task<Void, Never>?

    private static let fluidSpring = Animation.spring(response: 0.36, dampingFraction: 0.90)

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
                withAnimation(Self.fluidSpring) {
                    self.presented = true
                }
            }
        } else if !presented {
            withAnimation(Self.fluidSpring) {
                presented = true
            }
        }
    }

    func close() {
        guard mounted, !closing else { return }
        closing = true
        if keyboardHeight < 1 {
            finishClosing(animation: Self.fluidSpring)
            let current = transition
            completionTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, let self, self.transition == current else { return }
                self.keyboardHidden()
            }
        }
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
        let animation: Animation = closing
            ? .easeOut(duration: max(0.24, duration))
            : Self.fluidSpring
        if closing && height < 1 {
            finishClosing(animation: animation)
        } else if abs(keyboardHeight - height) > 0.5 {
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
}
