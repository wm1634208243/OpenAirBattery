import Foundation
import CryptoKit

enum ReleaseUpdateChecker {
    struct Package: Equatable {
        let url: URL
        let sha256: String
    }

    struct Update: Equatable {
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

    static func download(_ package: ReleaseUpdateChecker.Package, version: String,
                         session: URLSession = .shared,
                         destinationDirectory: URL? = nil) async throws -> URL {
        var request = URLRequest(url: package.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        let (temporaryURL, response) = try await session.download(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw DownloadError.invalidResponse
        }
        let digest = SHA256.hash(data: try Data(contentsOf: temporaryURL, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
        guard digest == package.sha256.lowercased() else { throw DownloadError.checksumMismatch }

        guard let folder = destinationDirectory ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            throw DownloadError.downloadsFolderUnavailable
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("OpenAirBattery-\(version)-universal.pkg")
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporaryURL)
        } else {
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
        }
        return destination
    }
}
