import Foundation
import CryptoKit

private final class GitHubFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let expected = "https://api.github.com/repos/wm1634208243/OpenAirBattery/releases/latest"
        let fixture = request.value(forHTTPHeaderField: "X-Test-Fixture")!
        if fixture == "offline" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        let packageData = Data("OpenAirBattery test package".utf8)
        if request.url?.path.hasSuffix("OpenAirBattery-1.6.10-universal.pkg") == true {
            let status = fixture == "package-http-error" ? 503 : 200
            let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                           httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if status == 200 { client?.urlProtocol(self, didLoad: packageData) }
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        precondition(request.url?.absoluteString == expected)
        precondition(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        precondition(request.cachePolicy == .reloadIgnoringLocalCacheData)

        let status = Int(fixture) ?? 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        // Even a valid body must not turn an HTTP error into a successful check.
        let digest = SHA256.hash(data: packageData).map { String(format: "%02x", $0) }.joined()
        let releaseTag = fixture == "missing-package" || fixture == "invalid-digest" ? "v1.6.10" : fixture
        let releaseVersion = releaseTag.hasPrefix("v") ? String(releaseTag.dropFirst()) : releaseTag
        let assets: [[String: Any]] = fixture == "missing-package" ? [] : [[
            "name": "OpenAirBattery-\(releaseVersion)-universal.pkg",
            "browser_download_url": "https://github.com/wm1634208243/OpenAirBattery/releases/download/\(releaseTag)/OpenAirBattery-\(releaseVersion)-universal.pkg",
            "digest": fixture == "invalid-digest" ? "sha256:bad" : "sha256:\(digest)"
        ]]
        let data = fixture == "broken-json" ? Data("not JSON".utf8) :
            (try! JSONSerialization.data(withJSONObject: [
                "tag_name": status == 200 ? releaseTag : "v9.0.0",
                "assets": assets
            ]))
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class DownloadEvents: @unchecked Sendable {
    struct Event {
        let status: ReleasePackageDownloader.Status
        let uptime: TimeInterval
    }

    private let lock = NSLock()
    private var recorded: [Event] = []

    func append(_ status: ReleasePackageDownloader.Status) {
        lock.lock()
        recorded.append(Event(status: status, uptime: ProcessInfo.processInfo.systemUptime))
        lock.unlock()
    }

    var values: [ReleasePackageDownloader.Status] {
        lock.lock()
        defer { lock.unlock() }
        return recorded.map(\.status)
    }

    var events: [Event] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

@main struct ReleaseUpdateTests {
    static func check(_ installed: String, _ fixture: String) async throws -> ReleaseUpdateChecker.Outcome {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubFixture.self]
        configuration.httpAdditionalHeaders = ["X-Test-Fixture": fixture]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        return try await ReleaseUpdateChecker.check(installedVersion: installed, session: session)
    }

    static func makeSession(fixture: String) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GitHubFixture.self]
        configuration.httpAdditionalHeaders = ["X-Test-Fixture": fixture]
        return URLSession(configuration: configuration)
    }

    static func verify(_ description: String, _ installed: String, _ fixture: String,
                       _ expected: ReleaseUpdateChecker.Outcome) async throws {
        let actual = try await check(installed, fixture)
        precondition(actual == expected, "\(description): got \(actual)")
        print("PASS \(description)")
    }

    static func verifyFailure(_ description: String, _ installed: String, _ fixture: String,
                              _ expected: (Error) -> Bool) async {
        do {
            _ = try await check(installed, fixture)
            preconditionFailure("\(description): unexpectedly succeeded")
        } catch {
            precondition(expected(error), "\(description): got \(error)")
            print("PASS \(description)")
        }
    }

    static func main() async throws {
        let packageData = Data("OpenAirBattery test package".utf8)
        let digest = SHA256.hash(data: packageData).map { String(format: "%02x", $0) }.joined()
        let update = ReleaseUpdateChecker.Update(
            version: "1.6.10",
            page: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/v1.6.10")!,
            package: ReleaseUpdateChecker.Package(
                url: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/download/v1.6.10/OpenAirBattery-1.6.10-universal.pkg")!,
                sha256: digest))
        try await verify("numeric comparison finds v1.6.10 after v1.6.9", "1.6.9", "v1.6.10",
                         .updateAvailable(update))
        try await verify("equal versions are current", "1.6.10", "v1.6.10", .noNewerRelease)
        try await verify("a local build ahead of GitHub is not downgraded", "2.0.0", "v1.6.10", .noNewerRelease)
        try await verify("omitted patch is equivalent to zero", "1.7", "v1.7.0", .noNewerRelease)
        try await verify("an unprefixed stable tag can be used", "1.6.8", "1.6.9",
                         .updateAvailable(ReleaseUpdateChecker.Update(
                            version: "1.6.9",
                            page: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/1.6.9")!,
                            package: ReleaseUpdateChecker.Package(
                                url: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/download/1.6.9/OpenAirBattery-1.6.9-universal.pkg")!,
                                sha256: digest))))
        for tag in ["v1..0", "v1.7.0-beta.1", "v99999999999999999999999.0.0", "unexpected/tag"] {
            await verifyFailure("rejects invalid stable tag \(tag)", "1.6.8", tag) {
                ($0 as? ReleaseUpdateChecker.CheckError) == .invalidVersion
            }
        }
        await verifyFailure("missing installed version is not reported as current", "", "v1.6.8") {
            ($0 as? ReleaseUpdateChecker.CheckError) == .invalidVersion
        }
        for code in ["403", "404", "429", "503"] {
            await verifyFailure("HTTP \(code) is a check failure", "1.6.8", code) {
                ($0 as? ReleaseUpdateChecker.CheckError) == .invalidResponse
            }
        }
        await verifyFailure("malformed JSON is a check failure", "1.6.8", "broken-json") { $0 is DecodingError }
        await verifyFailure("offline is a check failure", "1.6.8", "offline") {
            ($0 as? URLError)?.code == .notConnectedToInternet
        }
        await verifyFailure("a release without a PKG cannot be offered", "1.6.8", "missing-package") {
            ($0 as? ReleaseUpdateChecker.CheckError) == .missingPackage
        }
        await verifyFailure("an invalid asset digest is rejected", "1.6.8", "invalid-digest") {
            ($0 as? ReleaseUpdateChecker.CheckError) == .invalidPackage
        }

        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let session = makeSession(fixture: "package")
        defer { session.invalidateAndCancel() }
        let downloaded = try await ReleasePackageDownloader.download(
            update.package, version: update.version, session: session,
            destinationDirectory: temporaryDirectory)
        let downloadedData = try Data(contentsOf: downloaded)
        precondition(downloadedData == packageData, "downloaded PKG contents should match")
        print("PASS package download is saved after SHA-256 verification")
        let replacedDownload = try await ReleasePackageDownloader.download(
            update.package, version: update.version, session: session,
            destinationDirectory: temporaryDirectory)
        let replacedData = try Data(contentsOf: replacedDownload)
        precondition(replacedData == packageData, "a repeated verified download should replace the prior installer")
        print("PASS a verified re-download safely replaces the previous installer")

        let errorSession = makeSession(fixture: "package-http-error")
        defer { errorSession.invalidateAndCancel() }
        do {
            _ = try await ReleasePackageDownloader.download(
                update.package, version: update.version, session: errorSession,
                destinationDirectory: temporaryDirectory.appendingPathComponent("http-error", isDirectory: true))
            preconditionFailure("HTTP error response unexpectedly downloaded")
        } catch {
            precondition((error as? ReleasePackageDownloader.DownloadError) == .invalidResponse)
            print("PASS package download rejects HTTP error responses")
        }

        let badDirectory = temporaryDirectory.appendingPathComponent("bad", isDirectory: true)
        do {
            _ = try await ReleasePackageDownloader.download(
                ReleaseUpdateChecker.Package(url: update.package.url, sha256: String(repeating: "0", count: 64)),
                version: update.version, session: session,
                destinationDirectory: badDirectory)
            preconditionFailure("checksum mismatch unexpectedly succeeded")
        } catch {
            precondition((error as? ReleasePackageDownloader.DownloadError) == .checksumMismatch)
            precondition(!FileManager.default.fileExists(atPath: badDirectory.appendingPathComponent(
                "OpenAirBattery-\(update.version)-universal.pkg").path))
            print("PASS package download rejects a checksum mismatch")
        }

        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--download-test-server") {
            let server = URL(string: arguments[index + 1])!
            let data = Data(repeating: 0x4f, count: 512 * 1024)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let localSession = URLSession(configuration: .ephemeral)
            defer { localSession.invalidateAndCancel() }
            for path in ["known", "unknown"] {
                let events = DownloadEvents()
                let package = ReleaseUpdateChecker.Package(url: server.appendingPathComponent(path), sha256: digest)
                let result = try await ReleasePackageDownloader.download(
                    package, version: "test-\(path)", session: localSession,
                    destinationDirectory: temporaryDirectory, onProgress: { events.append($0) })
                let actual = try Data(contentsOf: result)
                precondition(actual == data)
                let values = events.values
                precondition(values.first == .downloading(.init(receivedBytes: 0, totalBytes: nil)))
                precondition(values.last == .verifying)
                let progress = values.compactMap { status -> ReleasePackageDownloader.TransferProgress? in
                    if case .downloading(let progress) = status { return progress }
                    return nil
                }
                precondition(progress.contains { $0.receivedBytes > 0 && $0.receivedBytes < data.count })
                precondition(zip(progress, progress.dropFirst()).allSatisfy { $0.receivedBytes <= $1.receivedBytes })
                let progressEvents = events.events.filter {
                    if case .downloading(let progress) = $0.status {
                        return progress.receivedBytes > 0
                    }
                    return false
                }
                let nonFinalProgressEvents = progressEvents.dropLast()
                let throttledIntervals = zip(nonFinalProgressEvents, nonFinalProgressEvents.dropFirst())
                precondition(throttledIntervals.allSatisfy { current, next in
                    next.uptime - current.uptime >= 0.20
                }, "progress reporting should be throttled")
                if path == "known" {
                    precondition(progress.last?.receivedBytes == Int64(data.count))
                    precondition(progress.last?.totalBytes == Int64(data.count))
                    precondition(progress.last?.fractionCompleted == 1)
                } else {
                    precondition(progress.allSatisfy { $0.totalBytes == nil && $0.fractionCompleted == nil })
                }
                print("PASS \(path)-length download reports monotonic throttled byte progress and verifies before saving")
            }

            let cancellationEvents = DownloadEvents()
            let package = ReleaseUpdateChecker.Package(url: server.appendingPathComponent("cancel"), sha256: digest)
            let cancelledFolder = temporaryDirectory.appendingPathComponent("cancelled")
            let transfer = Task {
                try await ReleasePackageDownloader.download(
                    package, version: "cancel", session: localSession,
                    destinationDirectory: cancelledFolder,
                    onProgress: { cancellationEvents.append($0) })
            }
            for _ in 0..<200 {
                if cancellationEvents.values.contains(where: {
                    if case .downloading(let progress) = $0 { return progress.receivedBytes > 0 }
                    return false
                }) { break }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            precondition(cancellationEvents.values.contains {
                if case .downloading(let progress) = $0 { return progress.receivedBytes > 0 }
                return false
            }, "cancellation test must reach an active transfer")
            transfer.cancel()
            do {
                _ = try await transfer.value
                preconditionFailure("a canceled transfer unexpectedly succeeded")
            } catch {
                precondition(error is CancellationError || (error as? URLError)?.code == .cancelled)
                precondition(!FileManager.default.fileExists(atPath: cancelledFolder.path))
                precondition(!cancellationEvents.values.contains(.verifying))
                print("PASS cancellation aborts an active transfer before verification or installer creation")
            }

            let retry = try await ReleasePackageDownloader.download(
                package, version: "retry", session: localSession, destinationDirectory: temporaryDirectory)
            let retryData = try Data(contentsOf: retry)
            precondition(retryData == data)
            print("PASS a canceled download can be retried successfully")

            precondition(ReleasePackageDownloader.TransferProgress(receivedBytes: 30, totalBytes: nil).fractionCompleted == nil)
            precondition(ReleasePackageDownloader.TransferProgress(receivedBytes: 30, totalBytes: 0).fractionCompleted == nil)
            precondition(ReleasePackageDownloader.TransferProgress(receivedBytes: 30, totalBytes: 20).fractionCompleted == 1)
            precondition(ReleasePackageDownloader.TransferProgress(receivedBytes: -1, totalBytes: 20).fractionCompleted == 0)
            print("PASS progress handles missing, zero and out-of-range byte counts")
        }

        if CommandLine.arguments.contains("--live") {
            // An opt-in smoke test of the real public endpoint, not a CI dependency.
            guard case let .updateAvailable(update) = try await ReleaseUpdateChecker.check(installedVersion: "0.0.0") else {
                preconditionFailure("Expected a published release newer than 0.0.0")
            }
            print("PASS GitHub reports \(update.version) at \(update.page) with \(update.package.url)")
        }
    }
}
