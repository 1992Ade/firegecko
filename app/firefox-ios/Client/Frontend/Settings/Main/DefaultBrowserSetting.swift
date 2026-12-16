// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Foundation

class DefaultBrowserSetting: Setting {
    override var accessibilityIdentifier: String? { return "DefaultBrowserSettings" }

    init(theme: Theme) {
        super.init(
            title: NSAttributedString(
                string: String.DefaultBrowserMenuItem,
                attributes: [NSAttributedString.Key.foregroundColor: theme.colors.actionPrimary]
            )
        )
    }

    override func onClick(_ navigationController: UINavigationController?) {
        TelemetryWrapper.gleanRecordEvent(category: .action,
                                          method: .open,
                                          object: .settingsMenuSetAsDefaultBrowser)
        // FireGecko: with TrollStore the setting only appears for "User" apps,
        // so explain the steps instead of opening Settings.
        let alert = UIAlertController(
            title: fgLocalized("Default browser", "Navigateur par défaut"),
            message: FireGeckoOnboarding.defaultBrowserSteps.enumerated()
                .map { "\($0.offset + 1). \($0.element)" }
                .joined(separator: "\n\n"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: fgLocalized("Got it", "Compris"), style: .default))
        navigationController?.present(alert, animated: true)
    }
}
