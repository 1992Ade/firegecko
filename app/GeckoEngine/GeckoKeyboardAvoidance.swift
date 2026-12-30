// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// Keeps the field being typed in above the on-screen keyboard.
///
/// WebKit does this by itself; with Gecko it is the app's job: the engine only
/// says where the focused field is. Without it, a field fixed to the bottom of
/// a page (chats) stayed behind the keyboard. As Reynard does (its
/// `ContentView.updateFocusedInputRelocation`), the page is moved up just
/// enough to show the field, never further than the top of the keyboard, and
/// comes back down with the keyboard.
@MainActor
final class GeckoKeyboardAvoidance: NSObject {
    private static let clearance: CGFloat = 12
    /// Narrower keyboards are floating ones (iPad): they can be moved away.
    private static let dockedWidthRatio: CGFloat = 0.8

    private weak var geckoView: GeckoView?
    private var offset: CGFloat = 0
    private var measuring: Task<Void, Never>?

    /// `geckoView` must fill its superview through constraints: only its
    /// transform is changed here.
    init(geckoView: GeckoView) {
        self.geckoView = geckoView
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
                           name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                           name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        reset(notification)
    }

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let geckoView, let container = geckoView.superview, let window = geckoView.window,
              let session = geckoView.session,
              // The address bar or another field of the app: the page stays put.
              session.engineView?.isFirstResponder == true,
              !session.isInHardwareKeyboardMode(),
              let value = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else {
            reset(notification)
            return
        }
        let screenFrame = value.cgRectValue
        let inWindow = window.convert(screenFrame, from: window.screen.coordinateSpace)
        guard inWindow.width >= window.bounds.width * Self.dockedWidthRatio,
              inWindow.maxY >= window.bounds.maxY - 8,
              inWindow.minY < window.bounds.maxY else {
            reset(notification)
            return
        }

        measuring?.cancel()
        measuring = Task { @MainActor [weak self, weak geckoView, weak container] in
            // Waits for the page to be laid out, then measures the field.
            let metrics = await session.focusedInputMetrics()
            guard !Task.isCancelled, let self, let geckoView, let container else { return }
            self.measuring = nil
            guard let window = container.window, geckoView.session === session else { return }
            guard let metrics else {
                self.reset(notification)
                return
            }
            window.layoutIfNeeded()
            let keyboardTop = container.convert(screenFrame, from: window.screen.coordinateSpace).minY
            // The page's place without the offset.
            let page = CGRect(x: geckoView.center.x - geckoView.bounds.width / 2,
                              y: geckoView.center.y - geckoView.bounds.height / 2,
                              width: geckoView.bounds.width, height: geckoView.bounds.height)
            let fieldBottom = page.minY + page.height * metrics.bottomRatio
            let needed = max(0, fieldBottom + Self.clearance - keyboardTop)
            let hidden = max(0, page.maxY - keyboardTop)
            // In a field taller than what is left, the caret stays in view.
            let caretLimit = metrics.caretTop.map { max(0, $0 - Self.clearance) } ?? hidden
            self.move(to: min(needed, hidden, caretLimit), notification)
        }
    }

    private func reset(_ notification: Notification) {
        measuring?.cancel()
        measuring = nil
        move(to: 0, notification)
    }

    private func move(to newOffset: CGFloat, _ notification: Notification) {
        guard let geckoView, abs(newOffset - offset) > 0.5 || (newOffset == 0 && offset != 0) else { return }
        offset = newOffset
        // The part of the page moved up must not cover the toolbar.
        if newOffset > 0 { geckoView.superview?.clipsToBounds = true }
        let transform = newOffset == 0 ? CGAffineTransform.identity : CGAffineTransform(translationX: 0, y: -newOffset)
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?
            .doubleValue ?? 0
        let curve = (notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?
            .uintValue ?? 0
        guard duration > 0 else {
            geckoView.transform = transform
            return
        }
        UIView.animate(withDuration: duration, delay: 0,
                       options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState,
                                 .allowUserInteraction],
                       animations: { geckoView.transform = transform })
    }
}
