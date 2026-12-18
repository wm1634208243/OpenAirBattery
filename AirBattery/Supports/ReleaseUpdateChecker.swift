import Foundation
import CryptoKit

enum ReleaseUpdateChecker {
    struct Package: Equatable, Sendable {
        let url: URL
        let sha256: String
    }

    struct Update: Equatable, Sendable {
        let version: String
        let page: URL
        let package: Package
    }

    enum Outcome: Equatable {
        case noNewerRelease
        case updateAvailable(Update)
    }

    enum CheckError: Error, Equatable {
        case invalidResponse
        case invalidVersion
        case missingPackage
        case invalidPackage
    }

    static let releasesPage = URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/latest")!
    private static let releaseTagPage = URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/")!
    private static let endpoint = URL(string: "https://api.github.com/repos/wm1634208243/OpenAirBattery/releases/latest")!

    private struct Release: Decodable {
        let tag_name: String
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let digest: String?
    }

    static func check(installedVersion: String, session: URLSession = .shared) async throws -> Outcome {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        // The app's Xcode project still supports macOS 11 with older toolchains.
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let response = response as? HTTPURLResponse, response.statusCode == 200, let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: CheckError.invalidResponse)
                }
            }.resume()
        }

        let release = try JSONDecoder().decode(Release.self, from: data)
        let tag = release.tag_name
        guard let installed = versionComponents(installedVersion),
              let published = versionComponents(tag) else {
            throw CheckError.invalidVersion
        }
        guard installed.lexicographicallyPrecedes(published) else { return .noNewerRelease }
        let version = published.map(String.init).joined(separator: ".")
        let expectedName = "OpenAirBattery-\(version)-universal.pkg"
        guard let asset = release.assets.first(where: { $0.name == expectedName }) else {
            throw CheckError.missingPackage
        }
        let expectedPrefix = "https://github.com/wm1634208243/OpenAirBattery/releases/download/\(tag)/"
        guard asset.browser_download_url.absoluteString.hasPrefix(expectedPrefix),
              let digest = asset.digest,
              digest.hasPrefix("sha256:"),
              isSHA256Hex(String(digest.dropFirst("sha256:".count))) else {
            throw CheckError.invalidPackage
        }
        let package = Package(url: asset.browser_download_url,
                              sha256: String(digest.dropFirst("sha256:".count)).lowercased())
        return .updateAvailable(Update(version: version,
                                       page: releaseTagPage.appendingPathComponent(tag),
                                       package: package))
    }

    private static func isSHA256Hex(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) || (65...70).contains($0) }
    }

    private static func versionComponents(_ version: String) -> [Int]? {
        let number = version.hasPrefix("v") ? version.dropFirst() : version[...]
        let fields = number.split(separator: ".", omittingEmptySubsequences: false)
        // Bundle versions can omit trailing components; stable release tags are numeric.
        guard (1...3).contains(fields.count),
              fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            return nil
        }
        let components = fields.compactMap { Int($0) }
        guard components.count == fields.count else { return nil }
        return components + Array(repeating: 0, count: 3 - components.count)
    }
}

enum ReleasePackageDownloader {
    enum DownloadError: Error, Equatable {
        case invalidResponse
        case checksumMismatch
        case downloadsFolderUnavailable
    }

    struct TransferProgress: Equatable, Sendable {
        let receivedBytes: Int64
        let totalBytes: Int64?

        var fractionCompleted: Double? {
            guard let totalBytes, totalBytes > 0 else { return nil }
            return min(1, max(0, Double(receivedBytes) / Double(totalBytes)))
        }
    }

    enum Status: Equatable, Sendable {
        case downloading(TransferProgress)
        case verifying
    }

    // Observe native task progress without a polling timer.
    private final class DownloadTransfer: @unchecked Sendable {
        private let onProgress: @Sendable (Status) -> Void
        private let lock = NSLock()
        private var task: URLSessionDownloadTask?
        private var observation: NSKeyValueObservation?
        private var isCancelled = false
        private var lastReportTime = -Double.infinity

        init(onProgress: @escaping @Sendable (Status) -> Void) {
            self.onProgress = onProgress
        }

        func start(request: URLRequest, session: URLSession,
                   continuation: CheckedContinuation<(URL, URLResponse), Error>) {
            lock.lock()
            guard !isCancelled else {
                lock.unlock()
                continuation.resume(throwing: CancellationError())
                return
            }
            let download = session.downloadTask(with: request) { location, response, error in
                self.finish()
                do {
                    if let error { throw error }
                    guard let location, let response else { throw DownloadError.invalidResponse }
                    // Completion-handler download files expire when the handler returns.
                    let retained = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).appendingPathExtension("pkg")
                    try FileManager.default.moveItem(at: location, to: retained)
                    continuation.resume(returning: (retained, response))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            task = download
            observation = download.observe(\.countOfBytesReceived) { [weak self] task, _ in
                self?.report(task)
            }
            lock.unlock()
            download.resume()
        }

        func cancel() {
            lock.lock()
            isCancelled = true
            let current = task
            lock.unlock()
            current?.cancel()
        }

        private func report(_ task: URLSessionDownloadTask) {
            let now = ProcessInfo.processInfo.systemUptime
            let received = max(0, task.countOfBytesReceived)
            let total = task.countOfBytesExpectedToReceive
            let finished = total > 0 && received >= total
            lock.lock()
            let shouldReport = !isCancelled && (finished || now - lastReportTime >= 0.25)
            if shouldReport { lastReportTime = now }
            lock.unlock()
            guard shouldReport else { return }
            onProgress(.downloading(TransferProgress(receivedBytes: received,
                                                    totalBytes: total > 0 ? total : nil)))
        }

        private func finish() {
            lock.lock()
            let currentObservation = observation
            observation = nil
            task = nil
            lock.unlock()
            currentObservation?.invalidate()
        }
    }

    static func download(_ package: ReleaseUpdateChecker.Package, version: String,
                         session: URLSession = .shared,
                         destinationDirectory: URL? = nil,
                         onProgress: @escaping @Sendable (Status) -> Void = { _ in }) async throws -> URL {
        try Task.checkCancellation()
        onProgress(.downloading(TransferProgress(receivedBytes: 0, totalBytes: nil)))
        var request = URLRequest(url: package.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        let transfer = DownloadTransfer(onProgress: onProgress)
        let downloadRequest = request
        let (temporaryURL, response) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                transfer.start(request: downloadRequest, session: session, continuation: continuation)
            }
        } onCancel: {
            transfer.cancel()
        }
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw DownloadError.invalidResponse
        }
        onProgress(.verifying)
        let digest = SHA256.hash(data: try Data(contentsOf: temporaryURL, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
        try Task.checkCancellation()
        guard digest == package.sha256.lowercased() else { throw DownloadError.checksumMismatch }

        guard let folder = destinationDirectory ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            throw DownloadError.downloadsFolderUnavailable
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("OpenAirBattery-\(version)-universal.pkg")
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporaryURL)
        } else {
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
        }
        return destination
    }
}
