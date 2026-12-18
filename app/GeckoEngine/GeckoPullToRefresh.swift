// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// Pull to refresh for GeckoWebView, from Reynard's WebContentView
// (minh-ton/reynard-browser, c503aeab): since that commit the engine only
// reports the page's overscroll at the top, and the app shows a
// UIRefreshControl on a scroll view behind the page and moves the page down
// with GeckoView.setContentTranslation.

import GeckoView
import UIKit

@MainActor
final class GeckoPullToRefresh: NSObject, UIScrollViewDelegate {
    private enum UX {
        static let refreshEndDelay: TimeInterval = 2.5
    }

    private weak var geckoView: GeckoView?
    private let onRefresh: () -> Void
    private let refreshScrollView = GeckoRefreshScrollView()
    private let refreshControl = UIRefreshControl()
    /// Light grey arrow shown while pulling, before the spinner takes over.
    private let arrow = UIImageView()
    private let refreshThreshold: CGFloat = 90
    private var arrowIsUp = false
    private var maxPull: CGFloat = 0
    private var overscrollPull: CGFloat = 0

    init(geckoView: GeckoView, in container: UIView, onRefresh: @escaping () -> Void) {
        self.geckoView = geckoView
        self.onRefresh = onRefresh
        super.init()
        refreshScrollView.translatesAutoresizingMaskIntoConstraints = false
        refreshScrollView.delegate = self
        refreshScrollView.refreshControl = refreshControl
        // No spinner: the green-to-yellow loading bar already shows progress.
        refreshControl.tintColor = .clear
        refreshControl.alpha = 0
        arrow.image = UIImage.fireGeckoGradientSymbol("arrow.down.circle.fill", pointSize: 30, edgeAt: .top)
        arrow.alpha = 0
        arrow.translatesAutoresizingMaskIntoConstraints = false
        refreshControl.addTarget(self, action: #selector(refreshControlDidTrigger), for: .valueChanged)
        container.insertSubview(refreshScrollView, belowSubview: geckoView)
        // Above the page: the page itself is moved down inside GeckoView, so a
        // view behind GeckoView stays hidden.
        container.insertSubview(arrow, aboveSubview: geckoView)
        arrow.isUserInteractionEnabled = false
        NSLayoutConstraint.activate([
            arrow.centerXAnchor.constraint(equalTo: geckoView.centerXAnchor),
            arrow.topAnchor.constraint(equalTo: geckoView.topAnchor, constant: 14),
        ])
        NSLayoutConstraint.activate([
            refreshScrollView.topAnchor.constraint(equalTo: geckoView.topAnchor),
            refreshScrollView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            refreshScrollView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor),
            refreshScrollView.bottomAnchor.constraint(equalTo: geckoView.bottomAnchor),
        ])
        geckoView.interactionDelegate = self
    }

    /// Called when the page changes, so a pull in progress doesn't carry over.
    func reset() {
        refreshScrollView.reset()
        updateContentTranslation()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateContentTranslation()
    }

    private func updateContentTranslation() {
        guard let geckoView else { return }
        let offset = refreshScrollView.contentOffset
        geckoView.setContentTranslation(CGPoint(x: -offset.x, y: -offset.y), clipTop: 0)
        // The scroll view's offset, or the engine's overscroll if the offset
        // didn't follow.
        let pull = max(-offset.y, overscrollPull, 0)
        maxPull = max(maxPull, pull)
        refreshControl.alpha = 0
        if refreshControl.isRefreshing {
            arrow.alpha = 0
        } else {
            let progress = min(pull / refreshThreshold, 1)
            arrow.alpha = pull > 8 ? progress : 0
            // Follows the finger down, and turns up (animated) once releasing
            // will refresh.
            let ready = progress >= 1
            let move = CGAffineTransform(translationX: 0, y: min(pull, refreshThreshold) * 0.5 - 20)
            let target = ready ? move.rotated(by: .pi) : move
            if ready != arrowIsUp {
                arrowIsUp = ready
                UIView.animate(withDuration: 0.2) { self.arrow.transform = target }
                if ready { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            } else {
                arrow.transform = target
            }
        }
    }

    @objc private func refreshControlDidTrigger() {
        arrow.alpha = 0
        onRefresh()
        // Hand the page back right away: the loading bar takes over.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [refreshControl] in
            if refreshControl.isRefreshing { refreshControl.endRefreshing() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + UX.refreshEndDelay) { [refreshControl] in
            if refreshControl.isRefreshing {
                refreshControl.endRefreshing()
            }
        }
    }
}

extension UIImage {
    enum FireGeckoGradientEdge { case top, leading }

    /// An SF Symbol filled with FireGecko's gradient: green on the side of the
    /// screen edge it comes from, yellow towards the middle of the screen.
    static func fireGeckoGradientSymbol(_ name: String, pointSize: CGFloat, edgeAt edge: FireGeckoGradientEdge) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        guard let symbol = UIImage(systemName: name, withConfiguration: config)?
            .withTintColor(.black, renderingMode: .alwaysOriginal) else { return nil }
        let green = UIColor(red: 0.30, green: 0.76, blue: 0.23, alpha: 1).cgColor
        let yellow = UIColor(red: 1.0, green: 0.82, blue: 0.12, alpha: 1).cgColor
        let renderer = UIGraphicsImageRenderer(size: symbol.size)
        return renderer.image { context in
            let rect = CGRect(origin: .zero, size: symbol.size)
            let cg = context.cgContext
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [green, yellow] as CFArray, locations: [0, 1]
            ) else { return }
            let end = edge == .top ? CGPoint(x: 0, y: rect.maxY) : CGPoint(x: rect.maxX, y: 0)
            cg.drawLinearGradient(gradient, start: .zero, end: end, options: [])
            symbol.draw(in: rect, blendMode: .destinationIn, alpha: 1)
        }
    }
}

extension GeckoPullToRefresh: GeckoViewInteractionDelegate {
    nonisolated func touchSequenceDidBegin(_ sequenceID: UInt64) {
        MainActor.assumeIsolated { refreshScrollView.beginPan(deviceCategory: 0) }
    }

    nonisolated func touchSequence(
        _ sequenceID: UInt64,
        didResolve inputHandling: GeckoInputHandling,
        scrollableEdges: GeckoScrollableEdges,
        overscrollAxes: GeckoOverscrollAxes
    ) {}

    nonisolated func touchSequenceDidEnd(_ sequenceID: UInt64) {
        MainActor.assumeIsolated {
            if maxPull > 1 {
                GeckoDiagnostics.log("refresh", "pull \(Int(maxPull)) pt (overscroll \(Int(overscrollPull))), arrow alpha \(String(format: "%.2f", arrow.alpha)), offset \(Int(refreshScrollView.contentOffset.y))")
            }
            maxPull = 0
            refreshScrollView.endPan()
        }
    }

    nonisolated func trackpadScrollDidBegin(_ delta: CGPoint, deviceCategory: UInt) {
        MainActor.assumeIsolated { refreshScrollView.beginPan(deviceCategory: deviceCategory) }
    }

    nonisolated func trackpadScrollDidUpdate(_ delta: CGPoint) {}

    nonisolated func trackpadScrollDidEnd() {
        MainActor.assumeIsolated { refreshScrollView.endPan() }
    }

    nonisolated func trackpadScrollDidCancel() {
        MainActor.assumeIsolated { refreshScrollView.endPan() }
    }

    nonisolated func compositorScrollPositionDidChange(_ scrollY: Double, zoom: Double) {}

    nonisolated func rootOverscrollDidChange(_ overscroll: CGPoint) {
        MainActor.assumeIsolated {
            overscrollPull = max(-overscroll.y, 0)
            refreshScrollView.updateOverscroll(overscroll)
            updateContentTranslation()
        }
    }

    nonisolated func rootOverscrollDidEnd(withVelocity velocity: CGPoint) {
        MainActor.assumeIsolated {
            overscrollPull = 0
            refreshScrollView.endOverscroll(velocity: velocity)
            updateContentTranslation()
        }
    }

    nonisolated func allowedEdgeSwipeDirections() -> GeckoEdgeSwipeDirections { [] }
    nonisolated func edgeSwipeDidBegin(_ direction: GeckoEdgeSwipeDirections) {}
    nonisolated func edgeSwipeDidChange(_ translation: CGPoint, timestamp: TimeInterval) {}
    nonisolated func edgeSwipeDidEnd(_ timestamp: TimeInterval) {}
    nonisolated func edgeSwipeDidCancel() {}
}

private final class GeckoRefreshScrollView: UIScrollView {
    private enum UX {
        static let bounceDecayRate: CGFloat = -0.01005
        static let bounceSettleDistance: CGFloat = 0.5
    }
    
    private var isPanning = false
    private var rubberBandCoefficient: CGFloat = 0
    private var overscrollOrigin: CGPoint?
    private var velocity = CGPoint.zero
    private var bounceDisplayLink: CADisplayLink?
    private var lastBounceTimestamp: CFTimeInterval = 0
    private var restingOffset: CGPoint {
        return CGPoint(x: 0, y: -adjustedContentInset.top)
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        scrollsToTop = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var isTracking: Bool {
        return isPanning && overscrollOrigin != nil
    }
    
    @objc(_isBouncing) private func isBouncingBack() -> Bool {
        return bounceDisplayLink != nil
    }
    
    // MARK: - Overscroll
    
    func beginPan(deviceCategory: UInt) {
        isPanning = true
        rubberBandCoefficient = Self.rubberBandCoefficient(for: deviceCategory)
    }
    
    func endPan() {
        isPanning = false
    }
    
    func updateOverscroll(_ overscroll: CGPoint) {
        stopBounce()
        let origin = overscrollOrigin ?? CGPoint(
            x: unbandedOffset(for: contentOffset.x, bound: restingOffset.x, range: bounds.width),
            y: unbandedOffsetY(for: contentOffset.y)
        )
        overscrollOrigin = origin
        contentOffset = CGPoint(
            x: rubberBandedOffset(for: origin.x + overscroll.x, bound: restingOffset.x, range: bounds.width),
            y: rubberBandedOffsetY(for: origin.y + overscroll.y)
        )
        
        if overscroll == .zero {
            endOverscroll(velocity: .zero)
        }
    }
    
    func endOverscroll(velocity: CGPoint) {
        overscrollOrigin = nil
        self.velocity = velocity
        startBounce()
    }
    
    func reset() {
        overscrollOrigin = nil
        velocity = .zero
        stopBounce()
        if refreshControl?.isRefreshing == true {
            UIView.performWithoutAnimation {
                refreshControl?.endRefreshing()
            }
        }
        contentOffset = restingOffset
    }
    
    // MARK: - Rubber Banding
    
    // UIScrollView's coefficient for each _scrollDeviceCategory: touch, small and large trackpads,
    // continuous mouse, and high and low resolution wheels.
    private static func rubberBandCoefficient(for deviceCategory: UInt) -> CGFloat {
        switch deviceCategory {
        case 1:
            return 0.715
        case 2, 4:
            return 0.17
        case 3:
            return 0.4
        case 5:
            return 0.5
        default:
            return 0.55
        }
    }
    
    private func rubberBandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger {
            return offset
        }
        
        let decoration = isPastTop ? refreshControlDecoration : 0
        return rubberBandedOffset(for: offset + decoration, bound: minimumOffset, range: bounds.height) - decoration
    }
    
    private func unbandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger {
            return offset
        }
        
        let decoration = isPastTop ? refreshControlDecoration : 0
        return unbandedOffset(for: offset + decoration, bound: minimumOffset, range: bounds.height) - decoration
    }
    
    private var refreshControlHeight: CGFloat {
        return refreshControl?.bounds.height ?? 0
    }
    
    private var refreshControlDecoration: CGFloat {
        return adjustedContentInset.top > 0 ? 0 : refreshControlHeight
    }
    
    private func rubberBandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let range = max(range, 1)
        let distance = rubberBandCoefficient * abs(offset - bound)
        let bandedDistance = range * distance / (range + distance)
        return offset < bound ? bound - bandedDistance : bound + bandedDistance
    }
    
    private func unbandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let range = max(range, 1)
        let bandedDistance = min(abs(offset - bound), range - 1)
        let distance = range * bandedDistance / (rubberBandCoefficient * (range - bandedDistance))
        return offset < bound ? bound - distance : bound + distance
    }
    
    // MARK: - Bounce
    
    private func startBounce() {
        stopBounce()
        guard contentOffset != restingOffset || velocity != .zero else {
            return
        }
        
        let displayLink = CADisplayLink(target: self, selector: #selector(stepBounce(_:)))
        if #available(iOS 15.0, *) {
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        }
        displayLink.add(to: .main, forMode: .common)
        bounceDisplayLink = displayLink
        lastBounceTimestamp = CACurrentMediaTime()
    }
    
    private func stopBounce() {
        bounceDisplayLink?.invalidate()
        bounceDisplayLink = nil
    }
    
    @objc private func stepBounce(_ displayLink: CADisplayLink) {
        let interval = CGFloat(displayLink.timestamp - lastBounceTimestamp) * 1000
        guard interval > 0 else {
            return
        }
        lastBounceTimestamp = displayLink.timestamp
        
        let restingOffset = self.restingOffset
        let offset = CGPoint(
            x: bounceStep(from: contentOffset.x, to: restingOffset.x, velocity: &velocity.x, interval: interval),
            y: bounceStep(from: contentOffset.y, to: restingOffset.y, velocity: &velocity.y, interval: interval)
        )
        if offset == restingOffset {
            stopBounce()
        }
        contentOffset = offset
    }
    
    private func bounceStep(
        from offset: CGFloat,
        to restingOffset: CGFloat,
        velocity: inout CGFloat,
        interval: CGFloat
    ) -> CGFloat {
        let decelerationFactor = decelerationRate.rawValue
        let decay = exp(UX.bounceDecayRate * interval)
        let deceleration = pow(decelerationFactor, interval)
        var offset = restingOffset + decay * (offset - restingOffset)
        offset += decelerationFactor * decay * velocity * (1 - deceleration) / (1 - decelerationFactor)
        velocity *= deceleration * decay
        
        if abs(offset - restingOffset) < UX.bounceSettleDistance {
            velocity = 0
            return restingOffset
        }
        return offset
    }
}
