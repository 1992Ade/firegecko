// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import GeckoView
import UIKit

/// Sites whose bot protection blocked FireGecko. Once DataDome (or a similar
/// service) flags the browser, the cookie it leaves keeps every later visit
/// blocked; clearing that site's data starts again from scratch, as a fresh
/// install did.
@MainActor
enum GeckoBlockedSites {
    private static let key = "FireGeckoBlockedSites"

    /// Hosts of the bot-protection pages that show a block or a challenge.
    private static let protectionHosts = [
        "captcha-delivery.com",      // DataDome
        "px-captcha.com", "px-cdn.net", "perimeterx.net", // HUMAN / PerimeterX
    ]

    struct Entry: Codable {
        let host: String
        let date: Date
    }

    static var entries: [Entry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return list.sorted { $0.date > $1.date }
    }

    private static func save(_ list: [Entry]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }

    /// Sites already retried automatically in this launch, so a site that
    /// blocks every identity can't reload in a loop.
    private static var retried: Set<String> = []

    /// The site a host belongs to, as stored: "www.thefork.fr" → "thefork.fr".
    static func site(for host: String) -> String {
        host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Called for each subframe a page loads: a protection page inside `pageURL`
    /// means that site blocked or challenged us. Returns true when FireGecko
    /// switched the site to another identity and cleared its data: the page
    /// should then be loaded again.
    static func noteSubframe(_ frameURL: URL, in pageURL: URL?) -> Bool {
        guard let frameHost = frameURL.host?.lowercased(),
              protectionHosts.contains(where: { frameHost == $0 || frameHost.hasSuffix("." + $0) }),
              let pageHost = pageURL?.host?.lowercased(), !pageHost.isEmpty else { return false }
        let site = site(for: pageHost)
        var list = entries.filter { $0.host != site }
        list.append(Entry(host: site, date: Date()))
        save(list)

        // DataDome's "t=fe" page is a puzzle the user can solve: leave it.
        // "t=bv" means blocked, nothing to solve.
        let query = URLComponents(url: frameURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if query.contains(where: { $0.name == "t" && $0.value == "fe" }) { return false }

        // The Android identity disagrees with what an iPhone shows a bot
        // protection (GPU, screen, fonts); try Gecko's real iPhone identity,
        // then the macOS one, once each per launch.
        let next: GeckoWebsiteMode.SiteIdentity?
        switch GeckoWebsiteMode.siteIdentity(for: site) {
        case nil: next = .iPhone
        case .iPhone: next = .desktop
        case .desktop: next = nil
        }
        guard let next, !retried.contains("\(site)#\(next.rawValue)") else { return false }
        retried.insert("\(site)#\(next.rawValue)")
        GeckoWebsiteMode.setSiteIdentity(next, for: site)
        return true
    }

    /// Clears the site's cookies and storage in the browser (web apps keep theirs).
    static func clearData(_ site: String) async {
        let flags = GeckoStorageController.cookies | GeckoStorageController.domStorages
            | GeckoStorageController.authSessions | GeckoStorageController.allCaches
        try? await GeckoStorageController.clearData(forSite: site, flags: flags, defaultContextOnly: true)
        if site.hasPrefix("www.") == false {
            try? await GeckoStorageController.clearData(forSite: "www." + site, flags: flags, defaultContextOnly: true)
        }
    }

    /// Clears the site's data and removes it from the list (its identity stays).
    static func clear(_ site: String) async {
        await clearData(site)
        save(entries.filter { $0.host != site })
    }

    /// Back to the default identity, with the site's data cleared.
    static func reset(_ site: String) async {
        GeckoWebsiteMode.setSiteIdentity(nil, for: site)
        retried = retried.filter { !$0.hasPrefix(site + "#") }
        await clear(site)
    }
}

/// Settings row: "Sites that blocked FireGecko".
final class FireGeckoBlockedSitesSetting: Setting {
    private static var titleText: String {
        fgLocalized("Sites That Blocked FireGecko", "Sites qui ont bloqué FireGecko")
    }

    init(delegate: SettingsDelegate?) {
        super.init(title: NSAttributedString(string: Self.titleText), delegate: delegate)
    }

    override var title: NSAttributedString? {
        guard let theme else { return NSAttributedString(string: Self.titleText) }
        return NSAttributedString(string: Self.titleText, attributes: [.foregroundColor: theme.colors.textPrimary])
    }

    override var accessoryType: UITableViewCell.AccessoryType { .disclosureIndicator }

    override func onClick(_ navigationController: UINavigationController?) {
        navigationController?.pushViewController(FireGeckoBlockedSitesViewController(), animated: true)
    }
}

final class FireGeckoBlockedSitesViewController: UITableViewController {
    private var entries: [GeckoBlockedSites.Entry] = []

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Blocked Sites", "Sites bloqués")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        reload()
    }

    private func reload() {
        entries = GeckoBlockedSites.entries
        navigationItem.rightBarButtonItem = entries.isEmpty ? nil : UIBarButtonItem(
            title: fgLocalized("Clear All", "Tout effacer"), style: .plain, target: self, action: #selector(clearAll)
        )
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(entries.count, 1)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        fgLocalized(
            "Some sites use a bot protection (DataDome…) that can block the browser by mistake, and every visit then stays blocked. When that happens, FireGecko clears the site's data and loads it again with another identity (iPhone, then computer). If a site still blocks, clear its data here and open it again. Your web apps keep their data.",
            "Certains sites utilisent une protection anti-robot (DataDome…) qui peut bloquer le navigateur par erreur, et chaque visite reste alors bloquée. Dans ce cas, FireGecko efface les données du site et le recharge avec une autre identité (iPhone, puis ordinateur). Si un site bloque encore, effacez ses données ici puis rouvrez-le. Vos web apps gardent leurs données."
        )
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        if entries.isEmpty {
            content.text = fgLocalized("No blocked site", "Aucun site bloqué")
            content.textProperties.color = .secondaryLabel
            cell.selectionStyle = .none
        } else {
            let entry = entries[indexPath.row]
            content.text = entry.host
            let identity: String
            switch GeckoWebsiteMode.siteIdentity(for: entry.host) {
            case .iPhone?: identity = fgLocalized("Identity: iPhone", "Identité : iPhone")
            case .desktop?: identity = fgLocalized("Identity: computer", "Identité : ordinateur")
            case nil: identity = fgLocalized("Identity: default", "Identité : par défaut")
            }
            content.secondaryText = identity + " · "
                + DateFormatter.localizedString(from: entry.date, dateStyle: .short, timeStyle: .short)
            content.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .default
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !entries.isEmpty else { return }
        let site = entries[indexPath.row].host
        let sheet = UIAlertController(title: site, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: fgLocalized("Clear Its Data", "Effacer ses données"), style: .default) { _ in
            Task { @MainActor in
                await GeckoBlockedSites.clear(site)
                self.reload()
            }
        })
        sheet.addAction(UIAlertAction(
            title: fgLocalized("Back to Default Identity", "Revenir à l’identité par défaut"), style: .destructive
        ) { _ in
            Task { @MainActor in
                await GeckoBlockedSites.reset(site)
                self.reload()
            }
        })
        sheet.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
            sheet.popoverPresentationController?.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func clearAll() {
        let hosts = entries.map(\.host)
        Task { @MainActor in
            for host in hosts { await GeckoBlockedSites.clear(host) }
            reload()
        }
    }
}
