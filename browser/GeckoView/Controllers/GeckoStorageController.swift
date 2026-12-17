//
//  GeckoStorageController.swift
//  Reynard
//
//  Created by Minh Ton on 23/6/26.
//

import Foundation

public enum GeckoStorageClearFlags {
    public static let cookies: Int64 = 1 << 0
    public static let networkCache: Int64 = 1 << 1
    public static let imageCache: Int64 = 1 << 2
    public static let history: Int64 = 1 << 3
    public static let domStorages: Int64 = 1 << 4
    public static let authSessions: Int64 = 1 << 5
    public static let allCaches: Int64 = networkCache | imageCache
}

public enum GeckoStorageController {
    /// - Parameter defaultContextOnly: keep the cookies and storage of sessions
    ///   that have a session context id (see GeckoSessionSettings.contextId).
    public static func clearData(flags: Int64, defaultContextOnly: Bool = false) async throws {
        _ = try await GeckoEventDispatcherWrapper.runtimeInstance.query(
            type: "GeckoView:ClearData",
            message: ["flags": flags, "defaultContextOnly": defaultContextOnly]
        )
    }
    
    public static func clearData(forSite host: String, flags: Int64, defaultContextOnly: Bool = false) async throws {
        _ = try await GeckoEventDispatcherWrapper.runtimeInstance.query(
            type: "GeckoView:ClearBaseDomainData",
            message: [
                "baseDomain": host,
                "flags": flags,
                "defaultContextOnly": defaultContextOnly,
            ]
        )
    }
    
    /// Deletes everything stored for one session context: cookies, storage,
    /// cache, permissions (see GeckoSessionSettings.contextId). Like Android's
    /// StorageController.clearDataForSessionContext.
    public static func clearData(sessionContextId contextId: String) {
        GeckoEventDispatcherWrapper.runtimeInstance.dispatch(
            type: "GeckoView:ClearSessionContextData",
            message: ["contextId": GeckoSessionSettings.safeSessionContextId(contextId)],
            callback: nil
        )
    }
    
    /// Copies the cookies of the default context for a site into a session
    /// context (FireGecko: a new web app starts with the browser's sign-in and
    /// bot-protection clearance for its site; the jars stay separate after).
    @discardableResult
    public static func copySiteCookies(host: String, toSessionContextId contextId: String) async throws -> Int {
        let result = try await GeckoEventDispatcherWrapper.runtimeInstance.query(
            type: "GeckoView:CopySiteCookiesToSessionContext",
            message: [
                "baseDomain": host,
                "contextId": GeckoSessionSettings.safeSessionContextId(contextId),
            ]
        )
        return ((result as? [String: Any])?["copied"] as? Int) ?? 0
    }

    public static func clearHistory(since startDate: Date?) async throws {
        if let startDate {
            _ = try await GeckoEventDispatcherWrapper.runtimeInstance.query(
                type: "GeckoView:ClearData",
                message: [
                    "flags": GeckoStorageClearFlags.history,
                    "from": prTime(from: startDate),
                    "to": prTime(from: Date()),
                ]
            )
            return
        }
        
        try await clearData(flags: GeckoStorageClearFlags.history)
    }
    
    public static func clearTranslationModelCache() async {
        _ = try? await GeckoEventDispatcherWrapper.runtimeInstance.query(
            type: "GeckoView:Translations:ManageModel",
            message: [
                "operation": "delete",
                "operationLevel": "cache",
            ]
        )
    }
    
    private static func prTime(from date: Date) -> Int64 {
        return Int64(date.timeIntervalSince1970 * 1_000_000)
    }
}
