// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import AVFoundation
import GeckoView
import UIKit

/// Page prompts (alert, confirm, select, file and color pickers...) and site
/// permission requests for one GeckoWebView.
@MainActor
final class GeckoWebViewPromptHandler: PromptDelegate, PermissionEmbedderDelegate {
    private let prompts: PromptPresenter
    private let permissions: PermissionPromptPresenter

    /// Media decisions for this app session, keyed by host and private mode.
    /// Other permissions are remembered by Gecko's permission manager.
    private static var mediaDecisions: [String: Bool] = [:]

    init(window: @escaping () -> UIWindow?) {
        prompts = PromptPresenter(window: window)
        permissions = PermissionPromptPresenter(window: window)
    }

    // MARK: - PromptDelegate

    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        await prompts.present(request, for: session)
    }

    func onPromptUpdate(session: GeckoSession, request: PromptRequest) {
        prompts.update(request)
    }

    func onPromptDismiss(session: GeckoSession, promptId: String) {
        prompts.dismiss(promptID: promptId)
    }

    // MARK: - PermissionEmbedderDelegate

    func permissionDelegate(decideContentPermission permission: ContentPermission,
                            session: GeckoSession) async -> ContentPermission.Value {
        guard let title = permission.alertTitle else { return .prompt }
        let allowed = await permissions.request(
            title: title,
            message: permission.alertMessage,
            cancelTitle: NSLocalizedString("Don’t Allow", comment: ""),
            for: session
        )
        let value: ContentPermission.Value = allowed ? .allow : .deny
        PermissionDelegate.setPermission(permission, value: value)
        return value
    }

    func permissionDelegate(decideMediaPermission request: MediaPermissionRequest,
                            session: GeckoSession) async -> Bool {
        let key = "\(session.isPrivateMode ? "p" : "n")|\(request.host)|\(request.videoRequested)|\(request.audioRequested)"
        let allowed: Bool
        if let decision = Self.mediaDecisions[key] {
            allowed = decision
        } else {
            allowed = await permissions.request(
                title: ContentPermission.mediaAlertTitle(
                    uri: request.uri,
                    videoRequested: request.videoRequested,
                    audioRequested: request.audioRequested
                ),
                message: nil,
                cancelTitle: NSLocalizedString("Don’t Allow", comment: ""),
                for: session
            )
            Self.mediaDecisions[key] = allowed
        }
        guard allowed else { return false }
        if request.videoRequested, !(await Self.systemAccess(for: .video)) { return false }
        if request.audioRequested, !(await Self.systemAccess(for: .audio)) { return false }
        return true
    }

    private static func systemAccess(for type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: type)
        default:
            return false
        }
    }
}
