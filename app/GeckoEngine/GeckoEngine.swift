// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import GeckoView
import WebEngine

/// `Engine` backed by Gecko (GeckoView from Reynard), the counterpart of
/// `WKEngine`. Same split as Firefox Android: app → concept-engine (WebEngine)
/// → browser-engine-gecko (this) → GeckoView.
///
/// The Gecko runtime itself is started by `GeckoRuntime.main` in the app's
/// entry point, before UIKit; this type only creates views and sessions.
@MainActor
public final class GeckoEngine: Engine {
    /// Storage context and display mode for every session this engine creates.
    /// Regular tabs use the default (nil) context; each web app gets its own.
    private let contextId: String?
    private let displayMode: GeckoDisplayMode

    public init(contextId: String? = nil, displayMode: GeckoDisplayMode = .browser) {
        self.contextId = contextId
        self.displayMode = displayMode
    }

    public func createView() -> EngineView {
        return GeckoEngineView(frame: .zero)
    }

    public func createSession(dependencies: EngineSessionDependencies) throws -> EngineSession {
        return GeckoEngineSession(isPrivate: false, contextId: contextId, displayMode: displayMode)
    }

    /// Private-browsing session (Gecko keeps it in a separate, memory-only store).
    public func createPrivateSession() -> GeckoEngineSession {
        return GeckoEngineSession(isPrivate: true, contextId: nil, displayMode: displayMode)
    }

    // Gecko manages its own processes; foreground/background is handled by
    // the runtime (RunningBoard assertions in Reynard's patches).
    public func warmEngine() {}
    public func idleEngine() {}

    // MARK: - Clearing data

    public func clearCaches() {
        Task { try? await GeckoStorageController.clearData(flags: GeckoStorageClearFlags.allCaches) }
    }

    public func clearCookies() {
        Task {
            try? await GeckoStorageController.clearData(
                flags: GeckoStorageClearFlags.cookies | GeckoStorageClearFlags.authSessions)
        }
    }

    public func clearOfflineWebsiteData() {
        Task { try? await GeckoStorageController.clearData(flags: GeckoStorageClearFlags.domStorages) }
    }

    /// Tracking protection keeps no per-site data to clear in Gecko.
    public func clearTrackingProtection() {}

    /// Everything a web app stored (its own session context).
    public static func clearWebAppData(contextId: String) {
        GeckoStorageController.clearData(sessionContextId: contextId)
    }
}
