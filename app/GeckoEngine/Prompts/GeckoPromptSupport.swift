// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

// The prompt and picker UI in this folder comes from Reynard
// (browser/Reynard/Client/Interface/ContentView/WebContent).

@MainActor
protocol PromptPresenting {
    func present(_ request: PromptRequest, for session: GeckoSession) async -> PromptResponse?
    func update(_ request: PromptRequest)
    func dismiss(promptID: String)
}

protocol PermissionPromptPresenting {
    @MainActor
    func request(title: String, message: String?, cancelTitle: String, for session: GeckoSession) async -> Bool
}

extension UIApplication {
    func topViewController(in window: UIWindow?) -> UIViewController? {
        guard var controller = window?.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}
