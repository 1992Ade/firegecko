// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import UIKit

/// "Add to Home Screen" in the share sheet.
final class AddWebAppActivity: UIActivity {
    private let pageURL: URL
    private let pageTitle: String?
    private let manifest: [String: Any]?

    init(pageURL: URL, pageTitle: String?, manifest: [String: Any]?) {
        self.pageURL = pageURL
        self.pageTitle = pageTitle
        self.manifest = manifest
        super.init()
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("org.firegecko.add-web-app") }
    override var activityTitle: String? { fgLocalized("Add to Home Screen", "Sur l’écran d’accueil") }
    override var activityImage: UIImage? { UIImage(systemName: "plus.app") }
    override class var activityCategory: UIActivity.Category { .action }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        ["http", "https"].contains(pageURL.scheme?.lowercased() ?? "")
    }

    override var activityViewController: UIViewController? {
        nonisolated(unsafe) let activity = self
        let pageURL = pageURL, pageTitle = pageTitle
        nonisolated(unsafe) let manifest = manifest
        return MainActor.assumeIsolated {
            let controller = AddWebAppViewController(pageURL: pageURL, pageTitle: pageTitle, manifest: manifest) {
                activity.activityDidFinish(true)
            }
            return UINavigationController(rootViewController: controller)
        }
    }
}

@MainActor
final class AddWebAppViewController: UIViewController, UITextFieldDelegate {
    private let pageURL: URL
    private let pageTitle: String?
    private let manifest: [String: Any]?
    private let onFinish: @MainActor () -> Void
    private var metadata: WebAppMetadata?

    private let iconView = UIImageView()
    private let nameField = UITextField()
    private let urlLabel = UILabel()
    private let noteLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    init(pageURL: URL, pageTitle: String?, manifest: [String: Any]?, onFinish: @escaping @MainActor () -> Void) {
        self.pageURL = pageURL
        self.pageTitle = pageTitle
        self.manifest = manifest
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = fgLocalized("Add to Home Screen", "Sur l’écran d’accueil")
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.onFinish()
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: fgLocalized("Add", "Ajouter"),
            primaryAction: UIAction { [weak self] _ in self?.add() }
        )
        navigationItem.rightBarButtonItem?.isEnabled = false

        iconView.layer.cornerRadius = 14
        iconView.layer.cornerCurve = .continuous
        iconView.clipsToBounds = true
        iconView.backgroundColor = .secondarySystemFill
        nameField.font = .preferredFont(forTextStyle: .title3)
        nameField.clearButtonMode = .whileEditing
        nameField.returnKeyType = .done
        nameField.delegate = self
        urlLabel.font = .preferredFont(forTextStyle: .footnote)
        urlLabel.textColor = .secondaryLabel
        urlLabel.text = pageURL.host
        noteLabel.font = .preferredFont(forTextStyle: .footnote)
        noteLabel.textColor = .secondaryLabel
        noteLabel.numberOfLines = 0
        noteLabel.text = fgLocalized(
            "TrollStore installs the icon on your Home Screen, no respring needed. The site opens full screen, "
                + "separate from the browser: its own cookies, sign-ins and history.",
            "TrollStore installe l’icône sur l’écran d’accueil, sans respring. Le site s’ouvre en plein écran, "
                + "séparé du navigateur : cookies, connexions et historique à part."
        )

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 12
        let texts = UIStackView(arrangedSubviews: [nameField, urlLabel])
        texts.axis = .vertical
        texts.spacing = 4
        let row = UIStackView(arrangedSubviews: [iconView, texts])
        row.spacing = 14
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        let stack = UIStackView(arrangedSubviews: [card, noteLabel])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 64),
            iconView.heightAnchor.constraint(equalToConstant: 64),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 24),
        ])

        spinner.startAnimating()
        Task { [weak self] in
            guard let self else { return }
            let metadata = await WebAppMetadata.fetch(pageURL: pageURL, pageTitle: pageTitle, geckoManifest: manifest)
            self.metadata = metadata
            iconView.image = metadata.icon
            nameField.text = metadata.name
            spinner.stopAnimating()
            navigationItem.rightBarButtonItem?.isEnabled = true
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    private func add() {
        guard let metadata else { return }
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let app = WebApp(
            id: WebApp.makeId(for: metadata.startURL),
            name: name.isEmpty ? metadata.name : name,
            startURL: metadata.startURL,
            scope: metadata.scope,
            themeColor: metadata.themeColor,
            backgroundColor: metadata.backgroundColor,
            lastURL: nil
        )
        WebAppStore.shared.save(app, icon: metadata.icon)
        navigationItem.rightBarButtonItem?.isEnabled = false
        spinner.startAnimating()

        Task { [weak self] in
            do {
                switch try await WebAppInstaller.install(app, icon: metadata.icon) {
                case .installed:
                    self?.showInstalled(app.name)
                case .needsManualInstall(let ipa):
                    self?.offerManualInstall(ipa)
                }
            } catch {
                self?.showError(error)
            }
        }
    }

    private func showInstalled(_ name: String) {
        spinner.stopAnimating()
        let alert = UIAlertController(
            title: fgLocalized("Added to Home Screen", "Ajoutée à l’écran d’accueil"),
            message: fgLocalized("“\(name)” is on your Home Screen.", "« \(name) » est sur ton écran d’accueil."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.onFinish() })
        present(alert, animated: true)
    }

    private func offerManualInstall(_ ipa: URL) {
        spinner.stopAnimating()
        let alert = UIAlertController(
            title: fgLocalized("Install with TrollStore", "Installer avec TrollStore"),
            message: fgLocalized(
                "FireGecko couldn’t install it by itself. Share the web app’s package to TrollStore to install it.",
                "FireGecko n’a pas pu l’installer lui-même. Partage le paquet de la web app vers TrollStore pour l’installer."
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: fgLocalized("Share…", "Partager…"), style: .default) { [weak self] _ in
            guard let self else { return }
            let share = UIActivityViewController(activityItems: [ipa], applicationActivities: nil)
            share.popoverPresentationController?.sourceView = view
            share.completionWithItemsHandler = { [weak self] _, _, _, _ in self?.onFinish() }
            present(share, animated: true)
        })
        alert.addAction(UIAlertAction(title: fgLocalized("Cancel", "Annuler"), style: .cancel) { [weak self] _ in
            self?.onFinish()
        })
        present(alert, animated: true)
    }

    private func showError(_ error: Error) {
        spinner.stopAnimating()
        navigationItem.rightBarButtonItem?.isEnabled = true
        let alert = UIAlertController(title: fgLocalized("Couldn’t add the web app", "Impossible d’ajouter la web app"),
                                      message: error.localizedDescription,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
