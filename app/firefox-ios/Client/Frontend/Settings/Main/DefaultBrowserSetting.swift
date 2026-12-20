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
        // FireGecko: Settings doesn't offer TrollStore apps as the default
        // browser (their entitlement isn't validated by an Apple profile), so
        // ask LaunchServices directly, as Settings does.
        Task { @MainActor in
            let result = await GeckoDefaultBrowser.makeDefault()
            let alert = UIAlertController(
                title: result.succeeded
                    ? fgLocalized("FireGecko is your default browser", "FireGecko est ton navigateur par défaut")
                    : fgLocalized("iOS refused", "iOS a refusé"),
                message: result.succeeded
                    ? fgLocalized("Links from other apps now open in FireGecko. Check by tapping a link in Notes.",
                                  "Les liens des autres apps s’ouvrent maintenant dans FireGecko. Vérifie en touchant un lien dans Notes.")
                    : fgLocalized("iOS's answer is in the diagnostic journal (Settings → Privacy):\n\(result.message)",
                                  "La réponse d’iOS est dans le journal de diagnostic (Réglages → Confidentialité) :\n\(result.message)"),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            navigationController?.present(alert, animated: true)
        }
    }
}
