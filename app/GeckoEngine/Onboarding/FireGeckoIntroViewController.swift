// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// FireGecko's first-run tour, shown once instead of Firefox's.
@MainActor
final class FireGeckoIntroViewController: UIViewController, UIScrollViewDelegate {
    private static let seenKey = "FireGeckoIntroSeen"

    static var shouldShow: Bool { !UserDefaults.standard.bool(forKey: seenKey) }

    /// Shows the tour over the browser the first time FireGecko opens.
    static func showIfNeeded(in window: UIWindow?) {
        guard shouldShow, !WebAppPresenter.shared.isShowing, var top = window?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        guard !(top is FireGeckoIntroViewController) else { return }
        let intro = FireGeckoIntroViewController()
        intro.modalPresentationStyle = .fullScreen
        top.present(intro, animated: true)
    }

    private struct Page {
        let image: UIImage?
        let title: String
        let text: String
    }

    private let pages: [Page] = [
        Page(image: UIImage(named: "splash"),
             title: fgLocalized("Welcome to FireGecko", "Bienvenue dans FireGecko"),
             text: fgLocalized("Firefox’s Gecko engine on your iPhone, in a browser you already know how to use.",
                               "Le moteur Gecko de Firefox sur ton iPhone, dans un navigateur que tu sais déjà utiliser.")),
        Page(image: UIImage(systemName: "apps.iphone.badge.plus"),
             title: fgLocalized("Your sites as apps", "Tes sites en apps"),
             text: fgLocalized("Share → Add to Home Screen: the site opens full screen, with its own cookies, accounts and history.",
                               "Partager → Sur l’écran d’accueil : le site s’ouvre en plein écran, avec ses propres cookies, comptes et historique.")),
        Page(image: UIImage(systemName: "shield.lefthalf.filled"),
             title: fgLocalized("Private by default", "Protégé par défaut"),
             text: fgLocalized("Ad and tracking scripts are blocked. You can change the protection level in Settings.",
                               "Les pisteurs publicitaires sont bloqués. Tu peux régler la protection dans les paramètres.")),
    ]

    private let scrollView = UIScrollView()
    private let pageControl = UIPageControl()
    private let button = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(row)
        for page in pages { row.addArrangedSubview(makePageView(page)) }

        pageControl.numberOfPages = pages.count
        pageControl.currentPageIndicatorTintColor = UIColor(red: 0.29, green: 0.72, blue: 0.20, alpha: 1)
        pageControl.pageIndicatorTintColor = .tertiaryLabel
        pageControl.isUserInteractionEnabled = false
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageControl)

        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = UIColor(red: 0.07, green: 0.42, blue: 0.85, alpha: 1)
        config.cornerStyle = .large
        config.buttonSize = .large
        button.configuration = config
        button.addAction(UIAction { [weak self] _ in self?.next() }, for: .primaryActionTriggered)
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        updateButton()

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: pageControl.topAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            row.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, multiplier: CGFloat(pages.count)),
            pageControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageControl.bottomAnchor.constraint(equalTo: button.topAnchor, constant: -16),
            button.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 12),
            button.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -12),
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
        ])
    }

    private func makePageView(_ page: Page) -> UIView {
        let imageView = UIImageView(image: page.image)
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = UIColor(red: 0.07, green: 0.42, blue: 0.85, alpha: 1)
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 96, weight: .regular)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.heightAnchor.constraint(equalToConstant: 160).isActive = true

        let title = UILabel()
        title.text = page.title
        title.font = .preferredFont(forTextStyle: .title1).withTraits(.traitBold)
        title.textAlignment = .center
        title.numberOfLines = 0

        let text = UILabel()
        text.text = page.text
        text.font = .preferredFont(forTextStyle: .body)
        text.textColor = .secondaryLabel
        text.textAlignment = .center
        text.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [imageView, title, text])
        stack.axis = .vertical
        stack.spacing = 18
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = UIView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -32),
        ])
        return container
    }

    private var currentPage: Int {
        guard scrollView.bounds.width > 0 else { return 0 }
        return Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        pageControl.currentPage = currentPage
        updateButton()
    }

    private func updateButton() {
        let last = currentPage >= pages.count - 1
        button.configuration?.title = last ? fgLocalized("Start browsing", "Commencer") : fgLocalized("Next", "Suivant")
    }

    private func next() {
        if currentPage >= pages.count - 1 {
            UserDefaults.standard.set(true, forKey: Self.seenKey)
            dismiss(animated: true)
        } else {
            let offset = CGPoint(x: CGFloat(currentPage + 1) * scrollView.bounds.width, y: 0)
            scrollView.setContentOffset(offset, animated: true)
        }
    }
}

private extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
