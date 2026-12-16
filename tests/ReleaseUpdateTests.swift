import Foundation

private final class GitHubFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let expected = "https://api.github.com/repos/wm1634208243/OpenAirBattery/releases/latest"
        precondition(request.url?.absoluteString == expected)
        precondition(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        precondition(request.cachePolicy == .reloadIgnoringLocalCacheData)

        let fixture = request.value(forHTTPHeaderField: "X-Test-Fixture")!
        if fixture == "offline" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        let status = Int(fixture) ?? 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        // Even a valid body must not turn an HTTP error into a successful check.
        let data = fixture == "broken-json" ? Data("not JSON".utf8) :
            try! JSONEncoder().encode(["tag_name": status == 200 ? fixture : "v9.0.0"])
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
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
        let tagPage = URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/v1.6.10")!
        try await verify("numeric comparison finds v1.6.10 after v1.6.9", "1.6.9", "v1.6.10",
                         .updateAvailable(version: "1.6.10", page: tagPage))
        try await verify("equal versions are current", "1.6.10", "v1.6.10", .noNewerRelease)
        try await verify("a local build ahead of GitHub is not downgraded", "2.0.0", "v1.6.10", .noNewerRelease)
        try await verify("omitted patch is equivalent to zero", "1.7", "v1.7.0", .noNewerRelease)
        try await verify("an unprefixed stable tag can be used", "1.6.8", "1.6.9",
                         .updateAvailable(version: "1.6.9", page: URL(string:
                            "https://github.com/wm1634208243/OpenAirBattery/releases/tag/1.6.9")!))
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

        if CommandLine.arguments.contains("--live") {
            // An opt-in smoke test of the real public endpoint, not a CI dependency.
            guard case let .updateAvailable(version, page) = try await ReleaseUpdateChecker.check(installedVersion: "0.0.0") else {
                preconditionFailure("Expected a published release newer than 0.0.0")
            }
            print("PASS GitHub reports \(version) at \(page)")
        }
    }
}
