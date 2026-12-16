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

extension UIColor {
    convenience init?(hexString: String) {
        self.init(cssHex: hexString.hasPrefix("#") ? hexString : "#" + hexString)
    }

    func toHexString() -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return "#000000" }
        return String(format: "#%02x%02x%02x",
                      Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }
}
