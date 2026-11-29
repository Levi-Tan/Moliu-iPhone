import SwiftUI
import UIKit

struct ComposerHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The full-height home page and editor share one vertical displacement.
/// Keep the editor (and its first responder) alive until keyboard dismissal finishes.
@MainActor final class ComposerMotion: ObservableObject {
    @Published private(set) var mounted = false
    @Published private(set) var presented = false
    @Published private(set) var closing = false
    @Published private(set) var keyboardHeight: CGFloat = 0
    @Published private(set) var duration: TimeInterval = 0.25
    @Published private(set) var curve: Int = 0
    private var lastKeyboardDuration: TimeInterval = 0.25
    private var transition = UUID()
    private var completionTask: Task<Void, Never>?

    func open() {
        completionTask?.cancel()
        transition = UUID()
        duration = 0.25; curve = 0
        closing = false
        mounted = true
        presented = true
    }

    func close() {
        guard mounted, !closing else { return }
        closing = true
        // A connected hardware keyboard, or an already dismissed software keyboard.
        if keyboardHeight < 1 {
            duration = 0.25; curve = 0
            finishClosing()
            // No keyboard lifecycle notification is expected with a hardware keyboard.
            let current = transition
            completionTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.transition == current else { return }
                self.keyboardHidden()
            }
        }
        // Otherwise ComposerView resigns focus. keyboardWillChangeFrame supplies timing.
    }

    func keyboardChanged(_ event: Notification, container: CGRect) {
        guard let info = event.userInfo,
              let frame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let overlap = container.intersection(frame)
        let height = overlap.isNull ? 0 : max(0, overlap.height)
        let reportedDuration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? lastKeyboardDuration
        if reportedDuration > 0 { lastKeyboardDuration = reportedDuration }
        // SwiftUI focus dismissal can report 0 here even though UIKit still animates
        // the keyboard. Reuse its last positive timing, retaining the responder until didHide.
        let duration = closing && reportedDuration == 0 ? lastKeyboardDuration : reportedDuration
        let curve = (info[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 0
        self.duration = duration; self.curve = curve
        if closing && height < 1 {
            finishClosing()
        } else {
            keyboardHeight = height
        }
    }

    func keyboardHidden() {
        guard closing else { return }
        mounted = false
        closing = false
        keyboardHeight = 0
    }

    private func finishClosing() {
        keyboardHeight = 0
        presented = false
        // Release the first responder only after the native keyboard finishes.
    }
}
