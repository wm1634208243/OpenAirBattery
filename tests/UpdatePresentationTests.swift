import AppKit
import SwiftUI
import Combine
import CryptoKit

@main
struct UpdatePresentationTests {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let update = ReleaseUpdateChecker.Update(
            version: "1.6.15",
            page: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/tag/v1.6.15")!,
            package: .init(
                url: URL(string: "https://github.com/wm1634208243/OpenAirBattery/releases/download/v1.6.15/OpenAirBattery-1.6.15-universal.pkg")!,
                sha256: String(repeating: "0", count: 64)))
        let progress = ReleasePackageDownloader.TransferProgress(receivedBytes: 4_400_000, totalBytes: 10_000_000)
        let fixtures: [(String, ReleaseUpdateController.State, Bool)] = [
            ("available", .result(.updateAvailable(update)), false),
            ("connecting", .downloading(update, .init(receivedBytes: 0, totalBytes: nil)), true),
            ("downloading", .downloading(update, progress), true),
            ("unknown-size", .downloading(update, .init(receivedBytes: 4_400_000, totalBytes: nil)), true),
            ("verifying", .verifying(update), true),
            ("opening-installer", .openingInstaller(update), true),
            ("installing", .installing(update), true),
            ("relaunching", .relaunching(update), true),
            ("cancelled", .downloadCancelled(update), false),
            ("failed", .downloadFailed(update), false)
        ]
        var checks = 0
        for (name, state, busy) in fixtures {
            let controller = ReleaseUpdateController(state: state)
            precondition(controller.isBusy == busy)
            checks += 1
            for locale in ["en", "zh-Hans"] {
                for scheme in [ColorScheme.light, .dark] {
                    let suffix = scheme == .dark ? "dark" : "light"
                    let view = UpdateSettingsView(updater: controller)
                        .environment(\.locale, Locale(identifier: locale))
                        .padding(16)
                        .frame(width: 390)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Color(nsColor: .windowBackgroundColor))
                        .environment(\.colorScheme, scheme)
                    let host = NSHostingView(rootView: view)
                    host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                    host.frame = CGRect(origin: .zero, size: host.fittingSize)
                    host.layoutSubtreeIfNeeded()
                    guard let bitmap = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: Int(host.frame.width * 2),
                        pixelsHigh: Int(host.frame.height * 2), bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                        preconditionFailure("Could not render \(name)-\(suffix)")
                    }
                    bitmap.size = host.frame.size
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    precondition(bitmap.pixelsWide == 780)
                    precondition(bitmap.pixelsHigh > 100 && bitmap.pixelsHigh < 500,
                                 "\(name): update controls should stay compact, got \(bitmap.pixelsHigh) pixels")
                    let file = URL(fileURLWithPath: CommandLine.arguments[1])
                        .appendingPathComponent("update-\(name)-\(locale)-\(suffix)@2x.png")
                    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
                    checks += 1
                }
            }
        }
        let controller = ReleaseUpdateController(state: .downloading(update, progress))
        controller.cancelDownload()
        guard case .downloadCancelled(let cancelled) = controller.state else {
            preconditionFailure("Cancel must immediately leave the download state")
        }
        precondition(cancelled == update && !controller.isBusy)
        controller.cancelDownload()
        precondition(!controller.isBusy)
        checks += 2
        let verifying = ReleaseUpdateController(state: .verifying(update))
        verifying.cancelDownload()
        guard case .downloadCancelled = verifying.state else {
            preconditionFailure("Verification must remain cancellable")
        }
        checks += 1
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = Data(repeating: 0x4f, count: 512 * 1024)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let local = ReleaseUpdateChecker.Update(
            version: "test", page: update.page,
            package: .init(url: URL(string: CommandLine.arguments[2])!.appendingPathComponent("known"), sha256: digest))
        var installerOpens = 0
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let live = ReleaseUpdateController(session: session, destinationDirectory: folder,
                                           automaticRestart: false, openInstaller: { url in
            precondition((try? Data(contentsOf: url)) == data)
            installerOpens += 1
            return true
        })
        var hadProgress = false
        var hadVerification = false
        let observer = live.$state.sink { state in
            if case .downloading(_, let progress) = state, progress.receivedBytes > 0 {
                hadProgress = true
            }
            if case .verifying = state { hadVerification = true }
        }
        live.downloadAndOpen(local)
        for _ in 0..<300 {
            if hadProgress { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        precondition(hadProgress && live.isBusy)
        live.cancelDownload()
        precondition(!live.isBusy && installerOpens == 0)
        // Retry immediately while canceled-task callbacks may still be pending.
        live.downloadAndOpen(local)
        for _ in 0..<500 {
            if !live.isBusy { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .installerOpened = live.state else {
            preconditionFailure("retry must reach Installer and ignore the canceled attempt")
        }
        precondition(installerOpens == 1 && hadVerification)
        observer.cancel()
        checks += 3
        let rejected = ReleaseUpdateController(session: session, destinationDirectory: folder,
                                               automaticRestart: false, openInstaller: { _ in
            preconditionFailure("A corrupt package must never reach Installer")
        })
        let corrupt = ReleaseUpdateChecker.Update(
            version: local.version, page: local.page,
            package: .init(url: local.package.url, sha256: String(repeating: "0", count: 64)))
        rejected.downloadAndOpen(corrupt)
        for _ in 0..<500 {
            if !rejected.isBusy { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .downloadFailed = rejected.state else {
            preconditionFailure("Invalid downloads must show the retry state")
        }
        let previousInstaller = folder.appendingPathComponent("OpenAirBattery-test-universal.pkg")
        precondition((try? Data(contentsOf: previousInstaller)) == data)
        let unavailable = ReleaseUpdateController(session: session, destinationDirectory: folder,
                                                  automaticRestart: false, openInstaller: { _ in false })
        unavailable.downloadAndOpen(local)
        for _ in 0..<500 {
            if !unavailable.isBusy { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard case .installerLaunchFailed(_, let saved) = unavailable.state else {
            preconditionFailure("Installer launch failures must expose the saved package")
        }
        precondition(saved == previousInstaller)
        checks += 2
        print("PASS updater UI receives live progress, cancels and immediately retries without stale state or duplicate installers")
        print("\(checks) update presentation and state checks passed")
    }
}
