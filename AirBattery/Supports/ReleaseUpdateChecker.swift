import Foundation

enum ReleaseUpdateChecker {
    enum Outcome: Equatable {
        case noNewerRelease
        case updateAvailable(version: String, page: URL)
    }

    enum CheckError: Error {
        case invalidResponse
        case invalidVersion
    }

    static let releasesPage = URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/latest")!
    private static let releaseTagPage = URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/")!
    private static let endpoint = URL(string: "https://api.github.com/repos/wm1634208243/OpenAirBattery/releases/latest")!

    private struct Release: Decodable {
        let tag_name: String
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

        let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
        guard let installed = versionComponents(installedVersion),
              let published = versionComponents(tag) else {
            throw CheckError.invalidVersion
        }
        guard installed.lexicographicallyPrecedes(published) else { return .noNewerRelease }
        return .updateAvailable(version: published.map(String.init).joined(separator: "."),
                                page: releaseTagPage.appendingPathComponent(tag))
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
