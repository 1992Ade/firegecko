// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import UIKit

/// Puts a web app on the Home Screen: a small app, installed with TrollStore,
/// that opens FireGecko on `firegecko-webapp://open?id=…`. FireGecko then shows
/// the site full screen in the web app's own Gecko context. If TrollStore
/// can't install it, a web clip with the same link (Safari shows for a moment).
@MainActor
enum WebAppInstaller {
    static let urlScheme = "firegecko-webapp"

    enum InstallError: LocalizedError {
        case refused

        var errorDescription: String? {
            fgLocalized("iOS refused to add the Home Screen icon.", "iOS a refusé d’ajouter l’icône sur l’écran d’accueil.")
        }
    }

    static func install(_ app: WebApp, icon: UIImage) async throws {
        var icons: [String: Data] = [:]
        for (file, side) in [("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180), ("AppIcon76x76@2x~ipad.png", 152)] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let size = CGSize(width: side, height: side)
            icons[file] = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
                icon.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        let files = icons
        let link = "\(urlScheme)://open?id=\(app.id)"
        let failure: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: FGInstallWebAppLauncher(app.id, app.name, link, files))
            }
        }
        guard let failure else {
            GeckoDiagnostics.log("webapp", "\(app.name): icon app installed")
            // The web clip an earlier version made for it, if any.
            FGRemoveProfile(app.bundleIdentifier)
            return
        }
        GeckoDiagnostics.log("webapp", "\(app.name): icon app not installed, web clip instead (\(failure))")
        guard installWebClip(for: app, icon: icon) else { throw InstallError.refused }
    }

    // MARK: - Web clip

    /// Installs a Home Screen web clip pointing at `firegecko-webapp://open?id=…`
    /// through a configuration profile, as an MDM would. SpringBoard shows it
    /// at once; tapping it goes through Safari, then FireGecko.
    /// Needs the `com.apple.managedconfiguration.profiled-access` entitlement;
    /// returns false when iOS refuses.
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
            // Safari shows for a moment before FireGecko: iOS hands it every web
            // clip. TargetApplicationBundleIdentifier doesn't change that here
            // (tested on iOS 15: FireGecko isn't a browser to iOS).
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
