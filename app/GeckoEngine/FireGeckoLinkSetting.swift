// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Foundation
import UIKit

/// Settings rows for FireGecko's help, bug reports and acknowledgements
/// (opened in a new tab) and its privacy page (shown in Settings).
final class FireGeckoLinkSetting: Setting {
    enum Page {
        case help, reportProblem, privacy, acknowledgements

        var url: URL? {
            let base = "https://github.com/1992Ade/firegecko"
            switch self {
            case .help: return URL(string: "\(base)#readme")
            case .reportProblem: return URL(string: "\(base)/issues")
            case .acknowledgements: return URL(string: "\(base)#acknowledgements")
            case .privacy: return nil
            }
        }

        var title: String {
            switch self {
            case .help: return fgLocalized("Help", "Aide")
            case .reportProblem: return fgLocalized("Report a Problem", "Signaler un problème")
            case .privacy: return fgLocalized("Privacy", "Confidentialité")
            case .acknowledgements: return fgLocalized("Thanks to Reynard and Firefox", "Remerciements à Reynard et Firefox")
            }
        }
    }

    private let page: Page

    init(_ page: Page, delegate: SettingsDelegate?) {
        self.page = page
        super.init(title: NSAttributedString(string: page.title), delegate: delegate)
    }

    override var title: NSAttributedString? {
        guard let theme else { return NSAttributedString(string: page.title) }
        return NSAttributedString(string: page.title, attributes: [.foregroundColor: theme.colors.textPrimary])
    }

    override var accessoryType: UITableViewCell.AccessoryType { page == .privacy ? .disclosureIndicator : .none }

    override func onClick(_ navigationController: UINavigationController?) {
        if let url = page.url {
            delegate?.settingsOpenURLInNewTab(url)
        } else {
            navigationController?.pushViewController(FireGeckoPrivacyViewController(), animated: true)
        }
    }
}

/// FireGecko's privacy statement, in the app.
final class FireGeckoPrivacyViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Privacy", "Confidentialité")
        view.backgroundColor = .systemGroupedBackground

        let textView = UITextView()
        textView.isEditable = false
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 32, right: 16)
        textView.adjustsFontForContentSizeCategory = true
        textView.attributedText = Self.text()
        textView.linkTextAttributes = [.foregroundColor: UIColor.link]
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private static func text() -> NSAttributedString {
        let sections: [(String, String)] = (Locale.preferredLanguages.first ?? "").hasPrefix("fr") ? [
            ("FireGecko ne collecte rien",
             "Aucune donnée d’utilisation, aucun rapport de plantage, aucune publicité, aucun compte FireGecko. FireGecko n’a pas de serveur."),
            ("Tout reste sur ton iPhone",
             "Onglets, historique, favoris, mots de passe, téléchargements, données des sites et web apps restent sur l’appareil. Chaque web app garde ses cookies et ses comptes à part du navigateur. Effacer les données dans les réglages les supprime."),
            ("Connexions",
             "Comme tout navigateur, FireGecko se connecte aux sites que tu visites, à ton moteur de recherche et aux services du moteur Gecko (listes de protection contre le pistage et de navigation sécurisée), qui ne t’identifient pas."),
            ("Le compte Firefox",
             "Seul le compte Firefox (compte Mozilla), si tu t’y connectes pour synchroniser avec Firefox, dépend de Firefox : il est géré par Mozilla et sa politique de confidentialité s’applique. mozilla.org/privacy/mozilla-accounts"),
            ("Autorisations",
             "Caméra, micro et localisation ne servent que lorsqu’un site les demande et que tu acceptes, dans FireGecko puis dans iOS."),
        ] : [
            ("FireGecko collects nothing",
             "No usage data, no crash reports, no advertising, no FireGecko account. FireGecko has no servers."),
            ("Everything stays on your iPhone",
             "Tabs, history, bookmarks, passwords, downloads, site data and web apps stay on the device. Each web app keeps its cookies and accounts apart from the browser. Clearing data in Settings deletes them."),
            ("Connections",
             "Like any browser, FireGecko connects to the sites you visit, your search engine and the Gecko engine's services (tracking protection and Safe Browsing lists), which do not identify you."),
            ("The Firefox account",
             "Only the Firefox account (Mozilla account), if you sign in to sync with Firefox, depends on Firefox: Mozilla runs it and its privacy notice applies. mozilla.org/privacy/mozilla-accounts"),
            ("Permissions",
             "Camera, microphone and location are only used when a site asks and you allow it, in FireGecko and then in iOS."),
        ]
        let result = NSMutableAttributedString()
        for (heading, body) in sections {
            result.append(NSAttributedString(string: heading + "\n", attributes: [
                .font: UIFont.preferredFont(forTextStyle: .headline), .foregroundColor: UIColor.label,
            ]))
            result.append(NSAttributedString(string: body + "\n\n", attributes: [
                .font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.secondaryLabel,
            ]))
        }
        let link = "mozilla.org/privacy/mozilla-accounts"
        let range = (result.string as NSString).range(of: link)
        if range.location != NSNotFound, let url = URL(string: "https://www.mozilla.org/privacy/mozilla-accounts/") {
            result.addAttribute(.link, value: url, range: range)
        }
        return result
    }
}
