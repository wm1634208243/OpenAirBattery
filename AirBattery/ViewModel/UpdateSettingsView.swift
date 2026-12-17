import SwiftUI
import AppKit

struct UpdateSettingsView: View {
    private enum UpdateCheckState {
        case idle
        case checking
        case result(ReleaseUpdateChecker.Outcome)
        case downloading(ReleaseUpdateChecker.Update)
        case installerOpened(ReleaseUpdateChecker.Update)
        case installerLaunchFailed(ReleaseUpdateChecker.Update, URL)
        case downloadFailed(ReleaseUpdateChecker.Update)
        case failed
    }

    @State private var state: UpdateCheckState = .idle
    private var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }
    private var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    var body: some View {
        SGroupBox(label: "Update") {
            HStack {
                Button("Check for Updates…", action: checkForUpdates)
                    .disabled(isChecking || isDownloading)
                if isChecking {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text("Checking for updates…"))
                }
                Spacer(minLength: 0)
            }
            HStack {
                status
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .foregroundColor(.secondary)
            if isDownloading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text("Downloading update…"))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .idle:
            Text("Check for updates to download the latest installer.")
        case .checking:
            Text("Checking for updates…")
        case .result(.noNewerRelease):
            Text("No newer release is available.")
        case .result(.updateAvailable(let update)):
            VStack(alignment: .leading, spacing: 4) {
                Text("Version \(update.version) is available.")
                Button("Download & Install…") { downloadAndOpen(update) }
                Link("Open Release Page", destination: update.page)
            }
        case .downloading(let update):
            Text("Downloading version \(update.version)…")
        case .installerOpened(let update):
            Text("Installer opened for version \(update.version). Follow the prompts to finish.")
        case .installerLaunchFailed(let update, let packageURL):
            VStack(alignment: .leading, spacing: 4) {
                Text("Version \(update.version) was downloaded, but Installer could not be opened.")
                Button("Show Download in Finder") { NSWorkspace.shared.activateFileViewerSelecting([packageURL]) }
            }
        case .downloadFailed(let update):
            VStack(alignment: .leading, spacing: 4) {
                Text("Could not download version \(update.version). Check your connection and try again.")
                Button("Try Download Again") { downloadAndOpen(update) }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 4) {
                Text("Could not check for updates. Try again later.")
                Link("Open Release Page", destination: ReleaseUpdateChecker.releasesPage)
            }
        }
    }

    @MainActor private func checkForUpdates() {
        guard !isChecking else { return }
        state = .checking
        Task {
            do {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                state = .result(try await ReleaseUpdateChecker.check(installedVersion: version))
            } catch {
                state = .failed
            }
        }
    }

    @MainActor private func downloadAndOpen(_ update: ReleaseUpdateChecker.Update) {
        guard !isDownloading else { return }
        state = .downloading(update)
        Task {
            do {
                let installerURL = try await ReleasePackageDownloader.download(
                    update.package, version: update.version)
                state = NSWorkspace.shared.open(installerURL)
                    ? .installerOpened(update)
                    : .installerLaunchFailed(update, installerURL)
            } catch {
                state = .downloadFailed(update)
            }
        }
    }
}
