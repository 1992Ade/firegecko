// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit
import WebEngine

/// `EngineView` hosting a `GeckoView`. A Gecko session's view can only be in
/// one GeckoView at a time, so `render(session:)` moves it here.
@MainActor
public final class GeckoEngineView: UIView, EngineView {
    private let geckoView = GeckoView(frame: .zero)
    private weak var renderedSession: GeckoEngineSession?

    override public init(frame: CGRect) {
        super.init(frame: frame)
        geckoView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(geckoView)
        NSLayoutConstraint.activate([
            geckoView.topAnchor.constraint(equalTo: topAnchor),
            geckoView.leadingAnchor.constraint(equalTo: leadingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: bottomAnchor),
            geckoView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func render(session: EngineSession) {
        guard let session = session as? GeckoEngineSession else { return }
        if renderedSession === session { return }

        renderedSession?.isActive = false
        geckoView.session = nil

        renderedSession = session
        geckoView.session = session.geckoSession
        session.isActive = true
    }
}
