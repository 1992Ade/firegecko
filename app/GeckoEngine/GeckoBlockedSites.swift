// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit

/// Cleans up what 1.5.0 and the nightlies after it did for sites behind a bot protection (DataDome):
/// a list of blocked sites with an identity per site, and Enhanced Tracking
/// Protection turned off on those sites. The blocks came from the network
/// address's reputation, and FireGecko's iPhone identity passes on a good
/// address, so tracking protection applies to every site again.
@MainActor
enum GeckoBlockedSites {
    /// The sites whose tracking protection those builds turned off.
    private static let formerExceptions = [
        "thefork.fr", "thefork.com", "thefork.it", "thefork.es", "thefork.be",
        "thefork.ch", "thefork.co.uk", "thefork.nl", "thefork.pt", "thefork.at",
        "lafourchette.com", "leboncoin.fr", "blablacar.fr", "blablacar.com",
    ]

    /// At startup, once.
    static func cleanUp() {
        let key = "FireGeckoBlockedSitesCleanedUp"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        var sites = Set(formerExceptions)
        if let data = UserDefaults.standard.data(forKey: "FireGeckoBlockedSites"),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            sites.formUnion(list.compactMap { $0["host"] as? String })
        }
        // 0 (UNKNOWN_ACTION) removes the permission.
        for site in sites {
            for host in [site, "www." + site] {
                PermissionDelegate.setPermission(uri: "https://\(host)", permissionKey: "trackingprotection", rawValue: 0)
                PermissionDelegate.setPermission(uri: "https://\(host)", permissionKey: "trackingprotection-pb",
                                                 rawValue: 0, privateMode: true)
            }
        }
        UserDefaults.standard.removeObject(forKey: "FireGeckoBlockedSites")
        UserDefaults.standard.removeObject(forKey: "FireGeckoSiteIdentities")
    }
}
