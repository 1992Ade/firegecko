// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Foundation
import UIKit

/// A Settings row that opens one of FireGecko's pages (help, privacy policy,
/// terms, bug reports) in place of Mozilla's.
final class FireGeckoLinkSetting: Setting {
    private let text: String
    private let link: URL
    private weak var settingsDelegate: AboutSettingsDelegate?

    enum Page {
        case help, reportProblem, privacy, terms, acknowledgements

        var url: URL {
            let base = "https://github.com/1992Ade/firegecko"
            switch self {
            case .help: return URL(string: "\(base)#readme")!
            case .reportProblem: return URL(string: "\(base)/issues")!
            case .privacy: return URL(string: "\(base)/blob/main/docs/PRIVACY.md")!
            case .terms: return URL(string: "\(base)/blob/main/docs/TERMS.md")!
            case .acknowledgements: return URL(string: "\(base)#acknowledgements")!
            }
        }

        var title: String {
            switch self {
            case .help: return fgLocalized("Help", "Aide")
            case .reportProblem: return fgLocalized("Report a Problem", "Signaler un problème")
            case .privacy: return fgLocalized("Privacy Policy", "Politique de confidentialité")
            case .terms: return fgLocalized("Terms of Use", "Conditions d’utilisation")
            case .acknowledgements: return fgLocalized("Thanks to Reynard and Firefox", "Remerciements à Reynard et Firefox")
            }
        }
    }

    init(_ page: Page, settingsDelegate: AboutSettingsDelegate?) {
        text = page.title
        link = page.url
        self.settingsDelegate = settingsDelegate
        super.init(title: NSAttributedString(string: page.title))
    }

    override var title: NSAttributedString? {
        guard let theme else { return NSAttributedString(string: text) }
        return NSAttributedString(string: text, attributes: [.foregroundColor: theme.colors.textPrimary])
    }

    override var url: URL? { link }

    override func onClick(_ navigationController: UINavigationController?) {
        guard let title else { return }
        settingsDelegate?.pressedYourRights(url: link, title: title)
    }
}
