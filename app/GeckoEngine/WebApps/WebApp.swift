// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import CryptoKit
import Foundation
import UIKit

/// A site added to the home screen. Each one runs in its own Gecko session
/// context, so its cookies, storage and history stay apart from the browser.
struct WebApp: Codable, Equatable {
    let id: String
    var name: String
    var startURL: URL
    var scope: URL?
    var themeColor: String?
    var backgroundColor: String?
    var lastURL: URL?

    var contextId: String { "webapp-\(id)" }
    var bundleIdentifier: String { "com.1992ade.firegecko.webapp.\(id)" }

    static func makeId(for startURL: URL) -> String {
        let digest = SHA256.hash(data: Data(startURL.absoluteString.utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    func isInScope(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let base = scope ?? startURL
        guard host == base.host?.lowercased() else { return false }
        return scope.map { url.path.hasPrefix($0.path) } ?? true
    }
}

@MainActor
final class WebAppStore {
    static let shared = WebAppStore()

    private(set) var apps: [String: WebApp] = [:]
    private let directory: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("WebApps", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([WebApp].self, from: data) {
            apps = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        }
    }

    private var indexURL: URL { directory.appendingPathComponent("webapps.json") }

    func iconURL(for id: String) -> URL { directory.appendingPathComponent("\(id).png") }

    func icon(for id: String) -> UIImage? { UIImage(contentsOfFile: iconURL(for: id).path) }

    func save(_ app: WebApp, icon: UIImage?) {
        apps[app.id] = app
        if let data = icon?.pngData() { try? data.write(to: iconURL(for: app.id)) }
        persist()
    }

    func updateLastURL(_ url: URL, for id: String) {
        guard var app = apps[id], app.lastURL != url else { return }
        app.lastURL = url
        apps[id] = app
        persist()
    }

    func remove(_ id: String) {
        apps.removeValue(forKey: id)
        try? FileManager.default.removeItem(at: iconURL(for: id))
        persist()
    }

    private func persist() {
        let list = apps.values.sorted { $0.name < $1.name }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: indexURL, options: .atomic) }
    }
}

/// FireGecko's own strings, in French or English until they move to the
/// localization files.
func fgLocalized(_ english: String, _ french: String) -> String {
    (Locale.preferredLanguages.first ?? "").hasPrefix("fr") ? french : english
}

extension UIColor {
    convenience init?(cssHex: String?) {
        guard var hex = cssHex?.trimmingCharacters(in: .whitespaces).lowercased(), hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return nil }
        let rgb = hex.count == 8 ? value >> 8 : value
        let alpha = hex.count == 8 ? CGFloat(value & 0xff) / 255 : 1
        self.init(red: CGFloat((rgb >> 16) & 0xff) / 255,
                  green: CGFloat((rgb >> 8) & 0xff) / 255,
                  blue: CGFloat(rgb & 0xff) / 255,
                  alpha: alpha)
    }

    var isLight: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (0.299 * red + 0.587 * green + 0.114 * blue) > 0.6
    }
}
