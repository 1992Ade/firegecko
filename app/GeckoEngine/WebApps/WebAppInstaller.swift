// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import UIKit

/// Puts a web app on the Home Screen as a web clip that opens
/// `firegecko-webapp://open?id=…`: FireGecko then shows the site full screen
/// in the web app's own Gecko context.
@MainActor
enum WebAppInstaller {
    static let urlScheme = "firegecko-webapp"

    enum InstallError: LocalizedError {
        case refused

        var errorDescription: String? {
            fgLocalized("iOS refused to add the Home Screen icon.", "iOS a refusé d’ajouter l’icône sur l’écran d’accueil.")
        }
    }

    static func install(_ app: WebApp, icon: UIImage) throws {
        guard installWebClip(for: app, icon: icon) else { throw InstallError.refused }
    }

    // MARK: - Web clip

    /// Installs a Home Screen web clip pointing at `firegecko-webapp://open?id=…`
    /// through a configuration profile, as an MDM would. SpringBoard shows it
    /// at once, and tapping it opens FireGecko straight into the web app.
    /// Needs the `com.apple.managedconfiguration.profiled-access` entitlement;
    /// returns false when iOS refuses, and the launcher app is used instead.
    static func installWebClip(for app: WebApp, icon: UIImage) -> Bool {
        guard let iconData = icon.pngData(),
              let url = URL(string: "\(urlScheme)://open?id=\(app.id)"),
              dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW) != nil,
              let connectionClass = NSClassFromString("MCProfileConnection") as? NSObject.Type else { return false }
        let clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "\(app.bundleIdentifier).clip",
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": app.name,
            "Label": app.name,
            "URL": url.absoluteString,
            "Icon": iconData,
            "IsRemovable": true,
            "Precomposed": true,
            "FullScreen": false,
            // iOS 14+: opens FireGecko itself instead of going through Safari.
            // Where iOS ignores it, the icon works as before.
            "TargetApplicationBundleIdentifier": Bundle.main.bundleIdentifier ?? "",
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": app.bundleIdentifier,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "FireGecko – \(app.name)",
            "PayloadDescription": fgLocalized("Home Screen icon for a FireGecko web app.",
                                              "Icône d’écran d’accueil d’une web app FireGecko."),
            "PayloadRemovalDisallowed": false,
            "PayloadContent": [clip],
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0) else {
            return false
        }
        let sharedSelector = NSSelectorFromString("sharedConnection")
        let installSelector = NSSelectorFromString("installProfileData:outError:")
        guard connectionClass.responds(to: sharedSelector),
              let connection = connectionClass.perform(sharedSelector)?.takeUnretainedValue() as? NSObject,
              connection.responds(to: installSelector) else { return false }
        typealias Install = @convention(c) (NSObject, Selector, NSData, UnsafeMutablePointer<NSError?>?) -> NSString?
        let install = unsafeBitCast(connection.method(for: installSelector), to: Install.self)
        var error: NSError?
        let identifier = install(connection, installSelector, data as NSData, &error)
        return identifier != nil && error == nil
    }
}
