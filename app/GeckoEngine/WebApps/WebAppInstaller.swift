// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import Network
import UIKit

/// Puts a web app on the home screen as a tiny app of its own, installed by
/// TrollStore. The tiny app only opens `firegecko-webapp://open?id=…`, and
/// FireGecko shows the site full screen in the web app's own context.
@MainActor
enum WebAppInstaller {
    static let urlScheme = "firegecko-webapp"

    enum Outcome {
        case openedTrollStore
        case needsManualInstall(URL)
    }

    static func install(_ app: WebApp, icon: UIImage) async throws -> Outcome {
        let ipa = try buildPackage(for: app, icon: icon)
        let server = try LocalFileServer(file: ipa)
        let port = try await server.start()
        guard let source = URL(string: "http://127.0.0.1:\(port)/\(ipa.lastPathComponent)"),
              var components = URLComponents(string: "apple-magnifier://install") else {
            throw CocoaError(.fileWriteUnknown)
        }
        components.queryItems = [URLQueryItem(name: "url", value: source.absoluteString)]
        guard let installURL = components.url else { throw CocoaError(.fileWriteUnknown) }

        // TrollStore downloads the package while FireGecko is in the background.
        let background = BackgroundTask(server: server)
        let opened = await UIApplication.shared.open(installURL)
        guard opened else {
            background.finish()
            return .needsManualInstall(ipa)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120 * 1_000_000_000)
            background.finish()
        }
        return .openedTrollStore
    }

    /// Keeps the app running in the background while TrollStore downloads.
    @MainActor
    private final class BackgroundTask {
        private var identifier = UIBackgroundTaskIdentifier.invalid
        private let server: LocalFileServer

        init(server: LocalFileServer) {
            self.server = server
            identifier = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.finish() }
            }
        }

        func finish() {
            server.stop()
            guard identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(identifier)
            identifier = .invalid
        }
    }

    // MARK: - Package

    static func buildPackage(for app: WebApp, icon: UIImage) throws -> URL {
        guard let stub = Bundle.main.url(forResource: "WebApp", withExtension: nil, subdirectory: "WebAppStub") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("webapp-\(app.id)", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let bundle = root.appendingPathComponent("Payload/WebApp.app", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        try FileManager.default.copyItem(at: stub, to: bundle.appendingPathComponent("WebApp"))
        for (name, side) in [("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180), ("AppIcon76x76@2x~ipad.png", 152)] {
            try resized(icon, to: CGFloat(side)).pngData()?.write(to: bundle.appendingPathComponent(name))
        }
        let iconFiles = ["CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"], "CFBundleIconName": "AppIcon"] as [String: Any]
        let info: [String: Any] = [
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": "WebApp",
            "CFBundleIdentifier": app.bundleIdentifier,
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": app.name,
            "CFBundleDisplayName": app.name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleIcons": ["CFBundlePrimaryIcon": iconFiles],
            "CFBundleIcons~ipad": ["CFBundlePrimaryIcon": iconFiles],
            "LSRequiresIPhoneOS": true,
            "MinimumOSVersion": "15.0",
            "UIDeviceFamily": [1, 2],
            "UILaunchScreen": [String: Any](),
            "UIRequiredDeviceCapabilities": ["arm64"],
            "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait",
                                                 "UIInterfaceOrientationLandscapeLeft",
                                                 "UIInterfaceOrientationLandscapeRight"],
            "FGWebAppID": app.id,
            "FGWebAppURLScheme": urlScheme,
            "FGThemeColor": app.themeColor ?? app.backgroundColor ?? "",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
        try plist.write(to: bundle.appendingPathComponent("Info.plist"))
        try Data("APPL????".utf8).write(to: bundle.appendingPathComponent("PkgInfo"))

        let ipa = FileManager.default.temporaryDirectory.appendingPathComponent("FireGecko-WebApp-\(app.id).ipa")
        try ZipWriter.write(directory: root, to: ipa, permissions: ["Payload/WebApp.app/WebApp": 0o755])
        return ipa
    }

    private static func resized(_ image: UIImage, to side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
}

// MARK: - ZIP

/// Writes an uncompressed ("stored") ZIP archive, enough for an .ipa.
enum ZipWriter {
    static func write(directory: URL, to destination: URL, permissions: [String: UInt16] = [:]) throws {
        let base = directory.standardizedFileURL.path
        var files: [(path: String, url: URL)] = []
        if let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let url as URL in enumerator {
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                var relative = String(url.standardizedFileURL.path.dropFirst(base.count + 1))
                if isDirectory { relative += "/" }
                files.append((relative, url))
            }
        }
        files.sort { $0.path < $1.path }

        var archive = Data()
        var central = Data()
        for file in files {
            let isDirectory = file.path.hasSuffix("/")
            let content = isDirectory ? Data() : try Data(contentsOf: file.url)
            let crc = CRC32.checksum(content)
            let name = Data(file.path.utf8)
            let offset = UInt32(archive.count)
            let mode = UInt32(isDirectory ? 0o040755 : 0o100000 | UInt32(permissions[file.path] ?? 0o644))

            archive.append(le32(0x04034b50))
            archive.append(le16(20)); archive.append(le16(0x0800)); archive.append(le16(0))
            archive.append(le16(0)); archive.append(le16(0x21))
            archive.append(le32(crc)); archive.append(le32(UInt32(content.count))); archive.append(le32(UInt32(content.count)))
            archive.append(le16(UInt16(name.count))); archive.append(le16(0))
            archive.append(name)
            archive.append(content)

            central.append(le32(0x02014b50))
            central.append(le16(0x0314)); central.append(le16(20)); central.append(le16(0x0800)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0x21))
            central.append(le32(crc)); central.append(le32(UInt32(content.count))); central.append(le32(UInt32(content.count)))
            central.append(le16(UInt16(name.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(mode << 16)); central.append(le32(offset))
            central.append(name)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.append(le32(0x06054b50))
        archive.append(le16(0)); archive.append(le16(0))
        archive.append(le16(UInt16(files.count))); archive.append(le16(UInt16(files.count)))
        archive.append(le32(UInt32(central.count))); archive.append(le32(centralOffset)); archive.append(le16(0))
        try archive.write(to: destination, options: .atomic)
    }

    private static func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB88320 ^ (value >> 1) : value >> 1 }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }
}

// MARK: - Local server

/// Serves one file over HTTP on the loopback interface, for TrollStore's
/// `apple-magnifier://install?url=` to download.
final class LocalFileServer: @unchecked Sendable {
    private let file: URL
    private let listener: NWListener
    private let queue = DispatchQueue(label: "org.firegecko.webapp-server")

    init(file: URL) throws {
        self.file = file
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard once.claim() else { return }
                    continuation.resume(returning: self?.listener.port?.rawValue ?? 0)
                case .failed(let error):
                    guard once.claim() else { return }
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
    }

    private final class Once: @unchecked Sendable {
        private var claimed = false
        private let lock = NSLock()

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !claimed else { return false }
            claimed = true
            return true
        }
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [file] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let isHead = request.hasPrefix("HEAD ")
            guard let body = try? Data(contentsOf: file) else {
                let response = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            let header = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                + "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var response = Data(header.utf8)
            if !isHead { response.append(body) }
            connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
