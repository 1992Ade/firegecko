// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import UIKit

/// Puts a web app on the home screen as a tiny app of its own, installed by
/// TrollStore. The tiny app only opens `firegecko-webapp://open?id=…`, and
/// FireGecko shows the site full screen in the web app's own context.
///
/// FireGecko runs TrollStore's own installer (`trollstorehelper install`) as
/// root, like TrollStore does. `apple-magnifier://install` is not used: on
/// devices where the Magnifier app was removed, iOS sends that link to the App
/// Store instead of TrollStore.
@MainActor
enum WebAppInstaller {
    static let urlScheme = "firegecko-webapp"

    enum Outcome {
        case installed
        case needsManualInstall(URL)
    }

    static func install(_ app: WebApp, icon: UIImage) async throws -> Outcome {
        // A web clip opens FireGecko directly (no launcher app shown first).
        if installWebClip(for: app, icon: icon) { return .installed }
        let ipa = try buildPackage(for: app, icon: icon)
        guard let helper = trollStoreHelperPath() else { return .needsManualInstall(ipa) }
        let path = ipa.path
        let status = await Task.detached(priority: .userInitiated) {
            spawnRoot(helper, ["install", path])
        }.value
        return status == 0 ? .installed : .needsManualInstall(ipa)
    }

    static func uninstall(_ app: WebApp) async -> Bool {
        guard let helper = trollStoreHelperPath() else { return false }
        let identifier = app.bundleIdentifier
        let status = await Task.detached(priority: .userInitiated) {
            spawnRoot(helper, ["uninstall", identifier])
        }.value
        return status == 0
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

    /// TrollStore (in an app container) or TrollStore Lite (jailbreak app).
    static func trollStoreHelperPath() -> String? {
        let fileManager = FileManager.default
        let candidates = [
            "/var/jb/Applications/TrollStoreLite.app/trollstorehelper",
            "/Applications/TrollStoreLite.app/trollstorehelper",
        ]
        if let found = candidates.first(where: { fileManager.isExecutableFile(atPath: $0) }) {
            return found
        }
        let containers = "/var/containers/Bundle/Application"
        for uuid in (try? fileManager.contentsOfDirectory(atPath: containers)) ?? [] {
            for name in ["TrollStore.app", "TrollStoreLite.app"] {
                let helper = "\(containers)/\(uuid)/\(name)/trollstorehelper"
                if fileManager.isExecutableFile(atPath: helper) { return helper }
            }
        }
        return nil
    }

    // MARK: - Package

    static func buildPackage(for app: WebApp, icon: UIImage) throws -> URL {
        guard let stub = Bundle.main.url(forResource: "WebApp", withExtension: nil, subdirectory: "WebAppStub") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("webapp-\(app.id)", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let bundle = root.appendingPathComponent("Payload/WebApp.app", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        try FileManager.default.copyItem(at: stub, to: bundle.appendingPathComponent("WebApp"))
        for (name, side) in [("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180), ("AppIcon76x76@2x~ipad.png", 152)] {
            try resized(icon, to: CGFloat(side)).pngData()?.write(to: bundle.appendingPathComponent(name))
        }
        let iconFiles = ["CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"], "CFBundleIconName": "AppIcon"] as [String: Any]
        let info: [String: Any] = [
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": "WebApp",
            "CFBundleIdentifier": app.bundleIdentifier,
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": app.name,
            "CFBundleDisplayName": app.name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleIcons": ["CFBundlePrimaryIcon": iconFiles],
            "CFBundleIcons~ipad": ["CFBundlePrimaryIcon": iconFiles],
            "LSRequiresIPhoneOS": true,
            "MinimumOSVersion": "15.0",
            "UIDeviceFamily": [1, 2],
            "UILaunchScreen": [String: Any](),
            "UIRequiredDeviceCapabilities": ["arm64"],
            "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait",
                                                 "UIInterfaceOrientationLandscapeLeft",
                                                 "UIInterfaceOrientationLandscapeRight"],
            "FGWebAppID": app.id,
            "FGWebAppURLScheme": urlScheme,
            "FGThemeColor": app.themeColor ?? app.backgroundColor ?? "",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
        try plist.write(to: bundle.appendingPathComponent("Info.plist"))
        try Data("APPL????".utf8).write(to: bundle.appendingPathComponent("PkgInfo"))

        let ipa = FileManager.default.temporaryDirectory.appendingPathComponent("FireGecko-WebApp-\(app.id).ipa")
        try ZipWriter.write(directory: root, to: ipa, permissions: ["Payload/WebApp.app/WebApp": 0o755])
        return ipa
    }

    private static func resized(_ image: UIImage, to side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
}

// MARK: - ZIP

/// Writes an uncompressed ("stored") ZIP archive, enough for an .ipa.
enum ZipWriter {
    static func write(directory: URL, to destination: URL, permissions: [String: UInt16] = [:]) throws {
        let base = directory.standardizedFileURL.path
        var files: [(path: String, url: URL)] = []
        if let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let url as URL in enumerator {
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                var relative = String(url.standardizedFileURL.path.dropFirst(base.count + 1))
                if isDirectory { relative += "/" }
                files.append((relative, url))
            }
        }
        files.sort { $0.path < $1.path }

        var archive = Data()
        var central = Data()
        for file in files {
            let isDirectory = file.path.hasSuffix("/")
            let content = isDirectory ? Data() : try Data(contentsOf: file.url)
            let crc = CRC32.checksum(content)
            let name = Data(file.path.utf8)
            let offset = UInt32(archive.count)
            let mode = UInt32(isDirectory ? 0o040755 : 0o100000 | UInt32(permissions[file.path] ?? 0o644))

            archive.append(le32(0x04034b50))
            archive.append(le16(20)); archive.append(le16(0x0800)); archive.append(le16(0))
            archive.append(le16(0)); archive.append(le16(0x21))
            archive.append(le32(crc)); archive.append(le32(UInt32(content.count))); archive.append(le32(UInt32(content.count)))
            archive.append(le16(UInt16(name.count))); archive.append(le16(0))
            archive.append(name)
            archive.append(content)

            central.append(le32(0x02014b50))
            central.append(le16(0x0314)); central.append(le16(20)); central.append(le16(0x0800)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0x21))
            central.append(le32(crc)); central.append(le32(UInt32(content.count))); central.append(le32(UInt32(content.count)))
            central.append(le16(UInt16(name.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(mode << 16)); central.append(le32(offset))
            central.append(name)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.append(le32(0x06054b50))
        archive.append(le16(0)); archive.append(le16(0))
        archive.append(le16(UInt16(files.count))); archive.append(le16(UInt16(files.count)))
        archive.append(le32(UInt32(central.count))); archive.append(le32(centralOffset)); archive.append(le16(0))
        try archive.write(to: destination, options: .atomic)
    }

    private static func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB88320 ^ (value >> 1) : value >> 1 }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }
}
