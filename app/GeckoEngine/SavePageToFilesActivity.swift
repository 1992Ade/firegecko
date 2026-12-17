// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import GeckoView
import UIKit
import UniformTypeIdentifiers

/// "Save to Files" in the share sheet, for a PDF shown in Gecko's viewer.
final class SavePageToFilesActivity: UIActivity {
    private let pageURL: URL

    init(pageURL: URL) {
        self.pageURL = pageURL
        super.init()
    }

    static func isApplicable(to url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.pathExtension.lowercased() == "pdf"
    }

    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("org.firegecko.save-to-files") }
    override var activityTitle: String? { fgLocalized("Save to Files", "Enregistrer dans Fichiers") }
    override var activityImage: UIImage? { UIImage(systemName: "folder") }
    override class var activityCategory: UIActivity.Category { .action }

    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }

    /// The share sheet closes first; the download and the Files picker are
    /// then shown from the browser, so cancelling the picker can't leave a
    /// sheet behind (it did with `activityViewController`).
    override func perform() {
        let url = pageURL
        activityDidFinish(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            MainActor.assumeIsolated {
                let window = UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.windows.first(where: \.isKeyWindow) }
                    .first
                guard let presenter = UIApplication.shared.topViewController(in: window) else { return }
                presenter.present(SaveToFilesViewController(url: url), animated: false)
            }
        }
    }
}

/// Downloads the file through Gecko (with the page's cookies), then asks where
/// to save it.
@MainActor
private final class SaveToFilesViewController: UIViewController, UIDocumentPickerDelegate {
    private let url: URL
    private let spinner = UIActivityIndicatorView(style: .large)
    private var didStart = false
    private var didFinish = false

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        spinner.startAnimating()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else { return }
        didStart = true
        Task { [weak self] in
            guard let self else { return }
            guard let file = await downloadWithTimeout() else {
                showFailure()
                return
            }
            let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        }
    }

    /// Gecko's response stream has hung once; never wait more than 30 s.
    private func downloadWithTimeout() async -> URL? {
        await withTaskGroup(of: URL?.self) { group in
            group.addTask { await self.download() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func showFailure() {
        spinner.stopAnimating()
        let alert = UIAlertController(
            title: fgLocalized("Couldn’t download the file", "Impossible de télécharger le fichier"),
            message: nil,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.finish() })
        present(alert, animated: true)
    }

    private func download() async -> URL? {
        let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(name.isEmpty ? "document.pdf" : name)
        try? FileManager.default.removeItem(at: destination)
        if let response = try? await GeckoWebExecutor.fetch(WebRequest(uri: url.absoluteString)),
           response.statusCode < 400, let body = response.body {
            nonisolated(unsafe) let stream = body
            let data = await Task.detached { () -> Data? in
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 64 * 1024)
                while true {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count < 0 { return nil }
                    if count == 0 { break }
                    data.append(buffer, count: count)
                }
                return data
            }.value
            if let data, !data.isEmpty, (try? data.write(to: destination)) != nil { return destination }
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              (try? data.write(to: destination)) != nil else { return nil }
        return destination
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.finish() } }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.finish() } }
    }

    /// Closes the picker (if still shown) and this screen.
    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        spinner.stopAnimating()
        if let presented = presentedViewController {
            presented.dismiss(animated: true) { [weak self] in self?.dismiss(animated: false) }
        } else {
            dismiss(animated: false)
        }
    }
}
