// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation
import GeckoView
import UIKit

/// Process entry point for the parent process: Gecko must start before UIKit
/// and runs `UIApplicationMain` itself, with the app's delegate class.
public enum GeckoStartup {
    public static func run(appDelegateClass: AnyClass) -> Never {
        GeckoJIT.shared.start()
        configureDocumentsSandboxExtension()
        GeckoRuntime.main(
            argc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appDelegateClass: appDelegateClass
        )
        exit(0)
    }

    /// Lets content processes read files the user picks from Documents (from Reynard's main.swift).
    private static func configureDocumentsSandboxExtension() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let handle = dlopen("/usr/lib/system/libsystem_sandbox.dylib", RTLD_LAZY),
              let symbol = dlsym(handle, "sandbox_extension_issue_file")
        else { return }

        typealias IssueFileExtension = @convention(c) (
            UnsafePointer<CChar>, UnsafePointer<CChar>, UInt32
        ) -> UnsafeMutablePointer<CChar>?
        let issue = unsafeBitCast(symbol, to: IssueFileExtension.self)

        guard let token = "com.apple.app-sandbox.read".withCString({ extensionClass in
            documents.path.withCString { issue(extensionClass, $0, 0) }
        }) else { return }

        setenv("MOZ_DOCUMENTS_SANDBOX_EXTENSION", String(cString: token), 1)
        free(token)
    }
}
