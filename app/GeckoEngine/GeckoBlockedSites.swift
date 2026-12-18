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
        let flags = GeckoStorageClearFlags.cookies | GeckoStorageClearFlags.domStorages
            | GeckoStorageClearFlags.authSessions | GeckoStorageClearFlags.allCaches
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
    private struct Row {
        let site: String
        let blockedAt: Date?
    }

    private var rows: [Row] = []

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Blocked Sites", "Sites bloqués")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addSite)
        )
        reload()
    }

    /// Sites that blocked FireGecko, and sites with their own identity.
    private func reload() {
        let blocked = Dictionary(GeckoBlockedSites.entries.map { ($0.host, $0.date) }, uniquingKeysWith: { a, _ in a })
        let sites = Set(blocked.keys).union(GeckoWebsiteMode.sitesWithIdentity)
        rows = sites.map { Row(site: $0, blockedAt: blocked[$0]) }.sorted {
            ($0.blockedAt ?? .distantPast, $1.site) > ($1.blockedAt ?? .distantPast, $0.site)
        }
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(rows.count, 1)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        fgLocalized(
            "Some sites use a bot protection (DataDome…) that can block the browser by mistake, and every visit then stays blocked. FireGecko normally presents itself as Firefox for Android; for these sites, choose another identity (iPhone or computer): its data is cleared so the site starts again from scratch. Add a site with +. Your web apps keep their data.",
            "Certains sites utilisent une protection anti-robot (DataDome…) qui peut bloquer le navigateur par erreur, et chaque visite reste alors bloquée. FireGecko se présente normalement comme Firefox pour Android ; pour ces sites, choisissez une autre identité (iPhone ou ordinateur) : leurs données sont effacées pour repartir de zéro. Ajoutez un site avec +. Vos web apps gardent leurs données."
        )
    }

    private func identityName(for site: String) -> String {
        switch GeckoWebsiteMode.siteIdentity(for: site) {
        case .iPhone?: return fgLocalized("Identity: iPhone", "Identité : iPhone")
        case .desktop?: return fgLocalized("Identity: computer", "Identité : ordinateur")
        case nil: return fgLocalized("Identity: default (Android)", "Identité : par défaut (Android)")
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        if rows.isEmpty {
            content.text = fgLocalized("No site", "Aucun site")
            content.textProperties.color = .secondaryLabel
            cell.selectionStyle = .none
        } else {
            let row = rows[indexPath.row]
            content.text = row.site
            var detail = identityName(for: row.site)
            if let date = row.blockedAt {
                detail += " · " + fgLocalized("blocked ", "bloqué le ")
                    + DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .short)
            }
            content.secondaryText = detail
            content.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .default
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !rows.isEmpty else { return }
        showActions(for: rows[indexPath.row].site, from: tableView.cellForRow(at: indexPath))
    }

    private func showActions(for site: String, from sourceView: UIView?) {
        let sheet = UIAlertController(title: site, message: nil, preferredStyle: .actionSheet)
        let choices: [(String, GeckoWebsiteMode.SiteIdentity?)] = [
            (fgLocalized("Identity: iPhone", "Identité : iPhone"), .iPhone),
            (fgLocalized("Identity: computer", "Identité : ordinateur"), .desktop),
            (fgLocalized("Identity: default (Android)", "Identité : par défaut (Android)"), nil),
        ]
        for (title, identity) in choices {
            sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                GeckoWebsiteMode.setSiteIdentity(identity, for: site)
                Task { @MainActor in
                    await GeckoBlockedSites.clear(site)
                    self.reload()
                }
            })
        }
        sheet.addAction(UIAlertAction(title: fgLocalized("Clear Its Data", "Effacer ses données"), style: .destructive) { _ in
            Task { @MainActor in
                await GeckoBlockedSites.clear(site)
                self.reload()
            }
        })
        sheet.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        if let sourceView {
            sheet.popoverPresentationController?.sourceView = sourceView
            sheet.popoverPresentationController?.sourceRect = sourceView.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func addSite() {
        let alert = UIAlertController(
            title: fgLocalized("Add a Site", "Ajouter un site"),
            message: fgLocalized("For example thefork.fr", "Par exemple thefork.fr"),
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.placeholder = "example.com"
        }
        alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel))
        alert.addAction(UIAlertAction(title: fgLocalized("Next", "Suivant"), style: .default) { [weak alert] _ in
            var text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let host = URL(string: text.contains("://") ? text : "https://" + text)?.host { text = host }
            guard !text.isEmpty else { return }
            self.showActions(for: GeckoBlockedSites.site(for: text), from: self.view)
        })
        present(alert, animated: true)
    }
}
