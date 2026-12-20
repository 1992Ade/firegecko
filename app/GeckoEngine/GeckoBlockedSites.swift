// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import GeckoView
import UIKit

/// Sites behind a bot protection (DataDome). Its script checks the browser
/// again on every page; when Enhanced Tracking Protection's tracker or
/// fingerprinter lists hold that script back, the clearance earned with the
/// puzzle is withdrawn at the next page. These sites get no tracking
/// protection, as with the shield's switch in Firefox.
///
/// (Until 1.5.1 this file also listed the sites that blocked FireGecko in
/// Settings and switched their identity. The block came from the network
/// address's reputation, not from the identity, and the detection never fired
/// because GeckoView doesn't report web iframes on iOS: both were removed.)
@MainActor
enum GeckoBlockedSites {
    /// Sites known to use DataDome.
    static let knownProtectedSites = [
        "thefork.fr", "thefork.com", "thefork.it", "thefork.es", "thefork.be",
        "thefork.ch", "thefork.co.uk", "thefork.nl", "thefork.pt", "thefork.at",
        "lafourchette.com", "leboncoin.fr", "blablacar.fr", "blablacar.com",
    ]

    /// Turns Enhanced Tracking Protection off for `site` and `www.site`.
    static func allowTrackers(on site: String) {
        let allow = ContentPermission.Value.allow.rawValue
        for host in [site, "www." + site] {
            PermissionDelegate.setPermission(uri: "https://\(host)", permissionKey: "trackingprotection", rawValue: allow)
            PermissionDelegate.setPermission(uri: "https://\(host)", permissionKey: "trackingprotection-pb",
                                             rawValue: allow, privateMode: true)
        }
    }

    /// At startup.
    static func applyTrackerExceptions() {
        for site in knownProtectedSites {
            allowTrackers(on: site)
        }
        // The list of blocked sites and the per-site identities are gone:
        // every site is back to the default identity.
        UserDefaults.standard.removeObject(forKey: "FireGeckoBlockedSites")
        UserDefaults.standard.removeObject(forKey: "FireGeckoSiteIdentities")

        // Once: a DataDome cookie earned while its script was blocked kept
        // TheFork blocked; start it again from scratch.
        let resetKey = "FireGeckoProtectedSitesReset1"
        guard !UserDefaults.standard.bool(forKey: resetKey) else { return }
        UserDefaults.standard.set(true, forKey: resetKey)
        Task { @MainActor in
            for site in knownProtectedSites where site.contains("fork") || site.contains("fourchette") {
                await clearData(site)
            }
        }
    }

    /// Clears the site's cookies and storage in the browser (web apps keep theirs).
    static func clearData(_ site: String) async {
        let flags = GeckoStorageClearFlags.cookies | GeckoStorageClearFlags.domStorages
            | GeckoStorageClearFlags.authSessions | GeckoStorageClearFlags.allCaches
        for host in [site, "www." + site] {
            try? await GeckoStorageController.clearData(forSite: host, flags: flags, defaultContextOnly: true)
        }
    }
}
