// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import UIKit

/// Making FireGecko the default browser without Settings.
///
/// Settings only offers browsers whose `com.apple.developer.web-browser`
/// entitlement an Apple provisioning profile validates. A TrollStore app has no
/// profile: LaunchServices reports `profileValidated = 0`, drops the app's
/// http/https URL schemes, and Settings shows no "Default Browser App" row
/// (diagnostic journal, 2026-12-20). Settings itself calls LaunchServices'
/// `-[LSApplicationWorkspace setDefaultWebBrowserToApplicationRecord:completionHandler:]`;
/// FireGecko calls it directly and reports what iOS answers.
@MainActor
enum GeckoDefaultBrowser {
    /// The app's LaunchServices record (`LSApplicationRecord`), or nil.
    private static func applicationRecord() -> NSObject? {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let recordClass = NSClassFromString("LSApplicationRecord") as? NSObject.Type else { return nil }
        let initSelector = NSSelectorFromString("initWithBundleIdentifier:allowPlaceholder:error:")
        guard recordClass.instancesRespond(to: initSelector),
              let allocated = recordClass.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() else { return nil }
        typealias Init = @convention(c) (
            AnyObject, Selector, NSString, Bool, AutoreleasingUnsafeMutablePointer<NSError?>?
        ) -> Unmanaged<AnyObject>?
        let initialize = unsafeBitCast(recordClass.instanceMethod(for: initSelector), to: Init.self)
        var error: NSError?
        let record = initialize(allocated, initSelector, bundleID as NSString, false, &error)?.takeRetainedValue()
        if let error { GeckoDiagnostics.log("browser", "record: \(error.localizedDescription)") }
        return record as? NSObject
    }

    /// Whether LaunchServices counts FireGecko as a web browser.
    static var isWebBrowser: Bool? {
        guard let record = applicationRecord(), record.responds(to: NSSelectorFromString("isWebBrowser")) else { return nil }
        return (record.value(forKey: "isWebBrowser") as? Bool)
    }

    /// Asks LaunchServices to make FireGecko the default browser. Returns
    /// whether it answered without an error, and what it answered.
    static func makeDefault() async -> (succeeded: Bool, message: String) {
        guard let record = applicationRecord() else {
            return (false, "LSApplicationRecord unavailable")
        }
        let isBrowser = record.responds(to: NSSelectorFromString("isWebBrowser"))
            ? String(describing: record.value(forKey: "isWebBrowser") ?? "?") : "?"
        let setSelector = NSSelectorFromString("setDefaultWebBrowserToApplicationRecord:completionHandler:")
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let workspace = workspaceClass.perform(NSSelectorFromString("defaultWorkspace"))?
                .takeUnretainedValue() as? NSObject,
              workspace.responds(to: setSelector) else {
            return (false, "setDefaultWebBrowserToApplicationRecord unavailable (isWebBrowser=\(isBrowser))")
        }
        // The completion block's argument is taken as a raw pointer: it is an
        // NSError (or nil) in the iOS versions seen so far, but a BOOL would
        // not be dereferenced.
        typealias SetDefault = @convention(c) (
            AnyObject, Selector, AnyObject, @convention(block) (UnsafeRawPointer?) -> Void
        ) -> Void
        let setDefault = unsafeBitCast(workspace.method(for: setSelector), to: SetDefault.self)
        let answer: String? = await withCheckedContinuation { continuation in
            setDefault(workspace, setSelector, record) { pointer in
                var text: String?
                if let pointer, UInt(bitPattern: pointer) > 0x1000 {
                    let object = Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
                    if let error = object as? NSError {
                        text = "\(error.domain) \(error.code): \(error.localizedDescription)"
                    } else {
                        text = String(describing: object)
                    }
                } else if let pointer {
                    text = "value \(UInt(bitPattern: pointer))"
                }
                continuation.resume(returning: text)
            }
        }
        let succeeded = answer == nil || answer == "value 1"
        let message = "isWebBrowser=\(isBrowser), answer: \(answer ?? "no error")"
        GeckoDiagnostics.log("browser", "set as default → \(message)")
        return (succeeded, message)
    }
}
