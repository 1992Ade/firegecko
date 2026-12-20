// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import ObjectiveC
import UIKit

/// A short journal of what FireGecko decided about navigations, links to
/// other apps, site identities and pull to refresh, shown in Settings so it
/// can be copied into a bug report. Kept in memory and in Caches (last 400
/// lines); nothing leaves the device.
@MainActor
enum GeckoDiagnostics {
    private static var lines: [String] = loadLines()
    private static let limit = 400
    private static var fileURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FireGeckoDiagnostics.log")
    }
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static func loadLines() -> [String] {
        guard let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FireGeckoDiagnostics.log"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    static func log(_ category: String, _ message: String) {
        let line = "\(timeFormatter.string(from: Date())) [\(category)] \(message)"
        lines.append(line)
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
        scheduleSave()
    }

    private static var saveScheduled = false
    private static func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated {
                saveScheduled = false
                guard let fileURL else { return }
                try? lines.joined(separator: "\n").write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }
    }

    static var text: String {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
        let header = "FireGecko \(version) · iOS \(UIDevice.current.systemVersion) · \(registration)"
        return ([header] + lines).joined(separator: "\n")
    }

    /// How iOS registered the app (TrollStore's "System" or "User") and
    /// whether LaunchServices sees the default-browser entitlement, which
    /// Settings needs to offer FireGecko as the default browser.
    static var registration: String {
        guard let proxyClass = NSClassFromString("LSApplicationProxy") as? NSObject.Type,
              let bundleID = Bundle.main.bundleIdentifier else { return "registration ?" }
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        guard proxyClass.responds(to: selector),
              let proxy = proxyClass.perform(selector, with: bundleID)?.takeUnretainedValue() as? NSObject
        else { return "registration ?" }
        let type = proxy.responds(to: NSSelectorFromString("applicationType"))
            ? (proxy.value(forKey: "applicationType") as? String ?? "?") : "?"
        var browser = "?"
        if proxy.responds(to: NSSelectorFromString("entitlements")),
           let entitlements = proxy.value(forKey: "entitlements") as? [String: Any] {
            browser = (entitlements["com.apple.developer.web-browser"] as? Bool) == true ? "yes" : "no"
        }
        return "registration \(type), default-browser entitlement \(browser)"
    }

    /// What LaunchServices knows about FireGecko as a browser, to find why
    /// Settings doesn't offer it as the default browser: the methods of its
    /// records that mention browsers or default apps, with the value of the
    /// argument-free ones (logged once per launch).
    static func logDefaultBrowserProbe() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        func methods(_ cls: AnyClass, classMethods: Bool = false) -> [String] {
            var count: UInt32 = 0
            let target: AnyClass = classMethods ? (object_getClass(cls) ?? cls) : cls
            guard let list = class_copyMethodList(target, &count) else { return [] }
            defer { free(list) }
            return (0..<Int(count)).map { NSStringFromSelector(method_getName(list[$0])) }
                .filter { $0.range(of: "rowser|efault|WebBrowser|claim", options: .regularExpression) != nil }
                .sorted()
        }
        // Only argument-free getters returning an object, a BOOL or an
        // integer: anything else could have side effects or throw.
        func values(of object: NSObject, _ names: [String]) -> String {
            names.compactMap { name -> String? in
                let selector = NSSelectorFromString(name)
                guard !name.contains(":"), !name.hasPrefix("set"), !name.hasPrefix("init"),
                      let method = class_getInstanceMethod(type(of: object), selector) else { return nil }
                let encoding = method_copyReturnType(method)
                defer { free(encoding) }
                guard ["@", "c", "B", "q", "Q", "i", "I"].contains(String(cString: encoding)) else { return nil }
                let value = object.value(forKey: name)
                return "\(name)=\(value.map { String(String(describing: $0).prefix(80)) } ?? "nil")"
            }
            .joined(separator: ", ")
        }
        if let recordClass = NSClassFromString("LSApplicationRecord") {
            log("browser", "LSApplicationRecord: \(methods(recordClass).joined(separator: " "))")
        }
        if let proxyClass = NSClassFromString("LSApplicationProxy") as? NSObject.Type {
            let names = methods(proxyClass)
            log("browser", "LSApplicationProxy: \(names.joined(separator: " "))")
            if let proxy = proxyClass.perform(NSSelectorFromString("applicationProxyForIdentifier:"), with: bundleID)?
                .takeUnretainedValue() as? NSObject {
                log("browser", "proxy: \(values(of: proxy, names + ["profileValidated", "signerOrganization", "applicationType"]))")
            }
        }
        log("browser", "isWebBrowser=\(GeckoDefaultBrowser.isWebBrowser.map { String($0) } ?? "?")")
        if let workspaceClass = NSClassFromString("LSApplicationWorkspace") {
            log("browser", "LSApplicationWorkspace: \(methods(workspaceClass).joined(separator: " "))")
        }
        if let defaultsClass = NSClassFromString("LSDefaultApplicationQueryResult") ?? NSClassFromString("LSDefaultAppsManager") {
            log("browser", "\(defaultsClass): \((methods(defaultsClass) + methods(defaultsClass, classMethods: true)).joined(separator: " "))")
        }
    }

    static func clear() {
        lines.removeAll()
        scheduleSave()
    }

    /// Shortens a URL for the journal (no query beyond 120 characters).
    static func short(_ url: URL?) -> String {
        guard let url else { return "nil" }
        let text = url.absoluteString
        return text.count > 160 ? String(text.prefix(160)) + "…" : text
    }
}

/// Settings row: "Diagnostic Journal".
final class FireGeckoDiagnosticsSetting: Setting {
    private static var titleText: String { fgLocalized("Diagnostic Journal", "Journal de diagnostic") }

    init(delegate: SettingsDelegate?) {
        super.init(title: NSAttributedString(string: Self.titleText), delegate: delegate)
    }

    override var title: NSAttributedString? {
        guard let theme else { return NSAttributedString(string: Self.titleText) }
        return NSAttributedString(string: Self.titleText, attributes: [.foregroundColor: theme.colors.textPrimary])
    }

    override var accessoryType: UITableViewCell.AccessoryType { .disclosureIndicator }

    override func onClick(_ navigationController: UINavigationController?) {
        navigationController?.pushViewController(FireGeckoDiagnosticsViewController(), animated: true)
    }
}

final class FireGeckoDiagnosticsViewController: UIViewController {
    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Diagnostic Journal", "Journal de diagnostic")
        view.backgroundColor = .systemBackground
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
        ])
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(share)),
            UIBarButtonItem(barButtonSystemItem: .trash, target: self, action: #selector(clear)),
        ]
        refresh()
    }

    private func refresh() {
        textView.text = GeckoDiagnostics.text
        let end = NSRange(location: max(textView.text.count - 1, 0), length: 1)
        textView.scrollRangeToVisible(end)
    }

    @objc private func share() {
        let sheet = UIActivityViewController(activityItems: [GeckoDiagnostics.text], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItems?.first
        present(sheet, animated: true)
    }

    @objc private func clear() {
        GeckoDiagnostics.clear()
        refresh()
    }
}
