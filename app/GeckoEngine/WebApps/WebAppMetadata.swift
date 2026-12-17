// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import GeckoView
import LinkPresentation
import UIKit

/// Name, icon and colors for a web app, found the way Safari does: the web app
/// `apple-touch-icon` first (made for iOS home screens), then the web app
/// manifest's icons, then the favicon, then a letter.
@MainActor
struct WebAppMetadata {
    var name: String
    var startURL: URL
    var scope: URL?
    var themeColor: String?
    var backgroundColor: String?
    var icon: UIImage

    /// Requests made outside Gecko are what bot protections (DataDome,
    /// Akamai…) flag: a browser user agent over Apple's network stack does not
    /// match its TLS fingerprint, and the address is then challenged, also in
    /// the new web app's empty cookie jar. So FireGecko asks as little as
    /// possible, as itself: the site's standard home screen icon first (a
    /// static image, as Safari does), the manifest Gecko already read, and
    /// the page itself only when neither gives an icon.
    static func fetch(pageURL: URL, pageTitle: String?, geckoManifest: [String: Any]?) async -> WebAppMetadata {
        var manifest = geckoManifest
        var page = HTMLHead(html: "", baseURL: pageURL)
        var icon: UIImage?
        var iconFromPage = false

        func firstIcon(_ candidates: [IconCandidate], background: String?) async -> UIImage? {
            for candidate in candidates.sorted(by: { $0.score > $1.score }) {
                if let data = await Self.download(candidate.url), let image = UIImage(data: data), image.size.width >= 16 {
                    return Self.homeScreenIcon(from: image, maskable: candidate.maskable, background: background)
                }
            }
            return nil
        }

        var rootIcons: [IconCandidate] = []
        if let host = pageURL.host, let scheme = pageURL.scheme {
            for name in ["apple-touch-icon.png", "apple-touch-icon-precomposed.png"] {
                if let url = URL(string: "\(scheme)://\(host)/\(name)") {
                    rootIcons.append(IconCandidate(url: url, size: 180, maskable: false, bonus: 2000))
                }
            }
        }
        let manifestBackground = (manifest?["background_color"] as? String) ?? (manifest?["theme_color"] as? String)
        // The icon iOS shows at the top of the share sheet (LinkPresentation,
        // which reads the page like Safari): the user sees it there, so it's
        // the one they expect, and it's usually the site's large home screen
        // icon. The requests below are only a fallback.
        if let shared = await Self.linkPresentationIcon(for: pageURL),
           min(shared.size.width * shared.scale, shared.size.height * shared.scale) >= 96 {
            icon = Self.homeScreenIcon(from: shared, maskable: false, background: manifestBackground)
        }
        if icon == nil {
            icon = await firstIcon(rootIcons, background: manifestBackground)
        }
        if icon == nil {
            icon = await firstIcon(Self.manifestIcons(manifest).map { $0.with(bonus: $0.maskable ? 1000 : 0) },
                                   background: manifestBackground)
        }
        if icon == nil || manifest == nil {
            let html = await Self.download(pageURL).flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) } ?? ""
            page = HTMLHead(html: html, baseURL: pageURL)
            iconFromPage = icon == nil
            if manifest == nil, let manifestURL = page.manifestURL,
               let data = await Self.download(manifestURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                manifest = Self.resolve(json, relativeTo: manifestURL)
            }
        }

        let fallbackName = page.appleTitle ?? pageTitle ?? page.title ?? pageURL.host ?? "Web App"
        let name = (manifest?["short_name"] as? String) ?? (manifest?["name"] as? String) ?? fallbackName
        let startURL = (manifest?["start_url"] as? String).flatMap { URL(string: $0) } ?? pageURL
        let scope = (manifest?["scope"] as? String).flatMap { URL(string: $0) }
        let theme = (manifest?["theme_color"] as? String) ?? page.themeColor
        let background = manifest?["background_color"] as? String

        if iconFromPage {
            var candidates: [IconCandidate] = page.touchIcons.map { $0.with(bonus: 2000) }
            if geckoManifest == nil {
                candidates += Self.manifestIcons(manifest).map { $0.with(bonus: $0.maskable ? 1000 : 0) }
            }
            candidates += page.icons
            if candidates.isEmpty, let host = pageURL.host, let scheme = pageURL.scheme,
               let favicon = URL(string: "\(scheme)://\(host)/favicon.ico") {
                candidates.append(IconCandidate(url: favicon, size: 32, maskable: false))
            }
            icon = await firstIcon(candidates, background: background ?? theme)
        }

        return WebAppMetadata(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            startURL: startURL,
            scope: scope,
            themeColor: theme,
            backgroundColor: background,
            icon: icon ?? Self.letterIcon(for: name, color: theme)
        )
    }

    /// Nonisolated so LinkPresentation's callbacks, which come on a background
    /// queue, are not treated as main-actor code (Swift 6 would trap).
    nonisolated private static func linkPresentationIcon(for url: URL) async -> UIImage? {
        await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            DispatchQueue.main.async {
                nonisolated(unsafe) let provider = LPMetadataProvider()
                provider.timeout = 10
                provider.startFetchingMetadata(for: url) { @Sendable metadata, _ in
                    _ = provider
                    guard let iconProvider = metadata?.iconProvider,
                          iconProvider.canLoadObject(ofClass: UIImage.self) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    iconProvider.loadObject(ofClass: UIImage.self) { @Sendable object, _ in
                        continuation.resume(returning: object as? UIImage)
                    }
                }
            }
        }
    }

    // MARK: - Icons

    struct IconCandidate {
        let url: URL
        let size: Int
        let maskable: Bool
        var bonus = 0

        func with(bonus: Int) -> IconCandidate {
            var copy = self
            copy.bonus = bonus
            return copy
        }

        /// Large icons first; very large ones lose a little so a 512 px icon
        /// is preferred over a 2000 px one.
        var score: Int {
            let fitted = size >= 180 ? 1000 - min(size - 180, 800) / 10 : size
            return fitted + bonus
        }
    }

    private static func manifestIcons(_ manifest: [String: Any]?) -> [IconCandidate] {
        guard let icons = manifest?["icons"] as? [[String: Any]] else { return [] }
        return icons.compactMap { icon in
            guard let src = icon["src"] as? String, let url = URL(string: src) else { return nil }
            let sizes: [String]
            if let list = icon["sizes"] as? [String] {
                sizes = list
            } else if let string = icon["sizes"] as? String {
                sizes = string.split(separator: " ").map(String.init)
            } else {
                sizes = []
            }
            let size = sizes.compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }.max()
                ?? (sizes.contains("any") ? 512 : 192)
            let purpose: [String]
            if let list = icon["purpose"] as? [String] {
                purpose = list
            } else {
                purpose = (icon["purpose"] as? String ?? "any").split(separator: " ").map(String.init)
            }
            guard purpose.contains("any") || purpose.contains("maskable") else { return nil }
            return IconCandidate(url: url, size: size, maskable: !purpose.contains("any"))
        }
    }

    /// An opaque square icon: iOS shows transparent pixels in black.
    static func homeScreenIcon(from image: UIImage, maskable: Bool, background: String?) -> UIImage {
        let side: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(cssHex: background) ?? .white
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            fill.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let small = image.size.width * image.scale < 96
            // Round or transparent logos (common in manifests) get a margin,
            // as Safari does, instead of touching the icon's edges.
            let inset: CGFloat = maskable ? 0 : (small ? side * 0.22 : (Self.hasTransparentCorners(image) ? side * 0.12 : 0))
            let box = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
            let ratio = min(box.width / image.size.width, box.height / image.size.height)
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                  width: size.width, height: size.height))
        }
    }

    private static func hasTransparentCorners(_ image: UIImage) -> Bool {
        guard let cgImage = image.cgImage, cgImage.alphaInfo != .none, cgImage.alphaInfo != .noneSkipLast,
              cgImage.alphaInfo != .noneSkipFirst else { return false }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        let corners = [0, side - 1, side * (side - 1), side * side - 1]
        return corners.contains { pixels[$0 * 4 + 3] < 128 }
    }

    static func letterIcon(for name: String, color: String?) -> UIImage {
        let side: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(cssHex: color) ?? UIColor(red: 0.29, green: 0.56, blue: 0.27, alpha: 1)
        let letter = name.first.map { String($0).uppercased() } ?? "?"
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            fill.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 96, weight: .semibold),
                .foregroundColor: fill.isLight ? UIColor.black : UIColor.white,
            ]
            let size = letter.size(withAttributes: attributes)
            letter.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attributes)
        }
    }

    // MARK: - Helpers

    /// Plain URLSession requests that say they come from FireGecko: GeckoWebExecutor
    /// responses lost the large icons, and a browser user agent here would not
    /// match Apple's network stack (see `fetch`).
    private static func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(Locale.preferredLanguages.prefix(3).joined(separator: ","), forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return data
    }

    private static func resolve(_ manifest: [String: Any], relativeTo base: URL) -> [String: Any] {
        var result = manifest
        for key in ["start_url", "scope"] {
            if let value = manifest[key] as? String, let url = URL(string: value, relativeTo: base) {
                result[key] = url.absoluteString
            }
        }
        if let icons = manifest["icons"] as? [[String: Any]] {
            result["icons"] = icons.map { icon -> [String: Any] in
                var icon = icon
                if let src = icon["src"] as? String, let url = URL(string: src, relativeTo: base) {
                    icon["src"] = url.absoluteString
                }
                return icon
            }
        }
        return result
    }
}

/// The few `<head>` tags a web app needs, read with regular expressions (no
/// HTML parser is available without a web view).
struct HTMLHead {
    var title: String?
    var appleTitle: String?
    var themeColor: String?
    var manifestURL: URL?
    var touchIcons: [WebAppMetadata.IconCandidate] = []
    var icons: [WebAppMetadata.IconCandidate] = []

    init(html: String, baseURL: URL) {
        let head = html.range(of: "</head>", options: .caseInsensitive).map { String(html[..<$0.lowerBound]) } ?? html
        if let range = head.range(of: "<title[^>]*>([^<]*)</title>", options: [.regularExpression, .caseInsensitive]) {
            let tag = String(head[range])
            title = tag.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .decodingBasicEntities
        }
        for tag in Self.tags(named: "meta", in: head) {
            let name = tag["name"]?.lowercased()
            if name == "apple-mobile-web-app-title", let value = tag["content"], !value.isEmpty {
                appleTitle = value.decodingBasicEntities
            } else if name == "theme-color", themeColor == nil, tag["media"] == nil || tag["media"]?.contains("light") == true {
                themeColor = tag["content"]
            }
        }
        for tag in Self.tags(named: "link", in: head) {
            guard let rel = tag["rel"]?.lowercased(), let href = tag["href"],
                  let url = URL(string: href.decodingBasicEntities, relativeTo: baseURL)?.absoluteURL else { continue }
            let size = (tag["sizes"] ?? "").split(separator: " ")
                .compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }.max()
            if rel.contains("manifest") {
                manifestURL = url
            } else if rel.contains("apple-touch-icon") {
                touchIcons.append(.init(url: url, size: size ?? 180, maskable: false))
            } else if rel.split(separator: " ").contains("icon") {
                icons.append(.init(url: url, size: size ?? (url.pathExtension.lowercased() == "svg" ? 0 : 32), maskable: false))
            }
        }
    }

    private static func tags(named name: String, in html: String) -> [[String: String]] {
        guard let tagRegex = try? NSRegularExpression(pattern: "<\(name)\\b[^>]*>", options: .caseInsensitive),
              let attributeRegex = try? NSRegularExpression(
                  pattern: "([a-zA-Z_:-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))") else { return [] }
        let ns = html as NSString
        return tagRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { match in
            let tag = ns.substring(with: match.range)
            let tagNS = tag as NSString
            var attributes: [String: String] = [:]
            for attribute in attributeRegex.matches(in: tag, range: NSRange(location: 0, length: tagNS.length)) {
                let key = tagNS.substring(with: attribute.range(at: 1)).lowercased()
                for group in 2...4 where attribute.range(at: group).location != NSNotFound {
                    attributes[key] = tagNS.substring(with: attribute.range(at: group))
                }
            }
            return attributes
        }
    }
}

private extension String {
    var decodingBasicEntities: String {
        replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
