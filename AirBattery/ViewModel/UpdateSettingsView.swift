import SwiftUI
import AppKit

@MainActor
final class ReleaseUpdateController: ObservableObject {
    static let shared = ReleaseUpdateController()

    enum State {
        case idle
        case checking
        case result(ReleaseUpdateChecker.Outcome)
        case downloading(ReleaseUpdateChecker.Update, ReleasePackageDownloader.TransferProgress)
        case verifying(ReleaseUpdateChecker.Update)
        case openingInstaller(ReleaseUpdateChecker.Update)
        case installerOpened(ReleaseUpdateChecker.Update)
        case installing(ReleaseUpdateChecker.Update)
        case relaunching(ReleaseUpdateChecker.Update)
        case installationCancelled(ReleaseUpdateChecker.Update)
        case installationFailed(ReleaseUpdateChecker.Update)
        case restartFailed(ReleaseUpdateChecker.Update, URL)
        case installerLaunchFailed(ReleaseUpdateChecker.Update, URL)
        case downloadCancelled(ReleaseUpdateChecker.Update)
        case downloadFailed(ReleaseUpdateChecker.Update)
        case failed
    }

    @Published private(set) var state: State
    private var downloadTask: Task<Void, Never>?
    private var downloadID: UUID?
    private let session: URLSession
    private let destinationDirectory: URL?
    private let openInstaller: (URL) -> Bool
    private let automaticRestart: Bool
    private var installationTask: Task<Void, Never>?
    private var installerProcess: Process?
    private var installationID: UUID?

    init(state: State = .idle, session: URLSession = .shared,
         destinationDirectory: URL? = nil,
         automaticRestart: Bool = true,
         openInstaller: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.state = state
        self.session = session
        self.destinationDirectory = destinationDirectory
        self.automaticRestart = automaticRestart
        self.openInstaller = openInstaller
    }

    var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .verifying, .openingInstaller, .installing, .relaunching: return true
        default: return false
        }
    }

    func checkForUpdates() {
        guard !isBusy else { return }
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

    func downloadAndOpen(_ update: ReleaseUpdateChecker.Update) {
        guard !isBusy else { return }
        let id = UUID()
        downloadID = id
        state = .downloading(update, .init(receivedBytes: 0, totalBytes: nil))
        downloadTask = Task {
            defer {
                if downloadID == id {
                    downloadTask = nil
                    downloadID = nil
                }
            }
            do {
                let installerURL = try await ReleasePackageDownloader.download(
                    update.package, version: update.version, session: session,
                    destinationDirectory: destinationDirectory,
                    onProgress: { status in
                        Task { @MainActor in
                            self.apply(status, update: update, id: id)
                        }
                    })
                try Task.checkCancellation()
                guard downloadID == id else { return }
                state = .openingInstaller(update)
                await Task.yield()
                try Task.checkCancellation()
                guard downloadID == id else { return }
                downloadID = nil
                if automaticRestart {
                    state = .installing(update)
                    if !beginInstallation(update: update, packageURL: installerURL, id: id) {
                        state = .installerLaunchFailed(update, installerURL)
                    }
                } else {
                    state = openInstaller(installerURL)
                        ? .installerOpened(update)
                        : .installerLaunchFailed(update, installerURL)
                }
            } catch {
                guard downloadID == id else { return }
                state = Task.isCancelled ? .downloadCancelled(update) : .downloadFailed(update)
            }
        }
    }

    func cancelDownload() {
        let update: ReleaseUpdateChecker.Update
        switch state {
        case .downloading(let current, _), .verifying(let current): update = current
        default: return
        }
        downloadTask?.cancel()
        downloadTask = nil
        downloadID = nil
        state = .downloadCancelled(update)
    }

    func openInstalledApplication(_ appURL: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration, completionHandler: nil)
    }

    private var installedApplicationURL: URL {
        URL(fileURLWithPath: "/Applications/OpenAirBattery.app")
    }

    private func beginInstallation(update: ReleaseUpdateChecker.Update,
                                   packageURL: URL, id: UUID) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-W", packageURL.path]
        process.terminationHandler = { [weak self] process in
            Task { @MainActor [weak self] in
                self?.installerDidTerminate(process, update: update, packageURL: packageURL, id: id)
            }
        }

        do {
            try process.run()
        } catch {
            return false
        }

        installerProcess = process
        installationID = id
        installationTask = Task { [weak self] in
            await self?.waitForInstallation(update: update, packageURL: packageURL, id: id)
        }
        return true
    }

    private func waitForInstallation(update: ReleaseUpdateChecker.Update,
                                     packageURL: URL, id: UUID) async {
        for _ in 0..<1_200 {
            guard !Task.isCancelled else { return }
            if installedVersion(at: installedApplicationURL) == update.version {
                completeInstallation(update: update, packageURL: packageURL, id: id)
                return
            }
            do {
                try await Task.sleep(nanoseconds: 500_000_000)
            } catch {
                return
            }
        }

        guard installationID == id, case .installing = state else { return }
        finishInstallation()
        state = .installationFailed(update)
    }

    private func installerDidTerminate(_ process: Process,
                                       update: ReleaseUpdateChecker.Update,
                                       packageURL: URL, id: UUID) {
        guard installationID == id, case .installing = state else { return }
        installerProcess = nil
        if installedVersion(at: installedApplicationURL) == update.version {
            completeInstallation(update: update, packageURL: packageURL, id: id)
        } else {
            finishInstallation()
            state = process.terminationStatus == 0
                ? .installationCancelled(update)
                : .installationFailed(update)
        }
    }

    private func completeInstallation(update: ReleaseUpdateChecker.Update,
                                      packageURL: URL, id: UUID) {
        guard installationID == id, case .installing = state else { return }
        installationTask?.cancel()
        installationTask = nil
        state = .relaunching(update)

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: installedApplicationURL,
                                            configuration: configuration) { [weak self] app, error in
            DispatchQueue.main.async {
                guard let self, self.installationID == id else { return }
                guard error == nil, app != nil else {
                    self.finishInstallation()
                    self.state = .restartFailed(update, self.installedApplicationURL)
                    return
                }
                self.finishInstallation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func finishInstallation() {
        installationTask?.cancel()
        installationTask = nil
        installerProcess = nil
        installationID = nil
    }

    private func installedVersion(at appURL: URL) -> String? {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = plist as? [String: Any] else {
            return nil
        }
        return dictionary["CFBundleShortVersionString"] as? String
    }

    private func apply(_ status: ReleasePackageDownloader.Status,
                       update: ReleaseUpdateChecker.Update, id: UUID) {
        guard downloadID == id, case .downloading(_, let previous) = state else { return }
        switch status {
        case .downloading(let progress):
            guard progress.receivedBytes >= previous.receivedBytes else { return }
            state = .downloading(update, progress)
        case .verifying:
            state = .verifying(update)
        }
    }
}

@MainActor
struct UpdateSettingsView: View {
    @ObservedObject var updater: ReleaseUpdateController = .shared

    var body: some View {
        SGroupBox(label: "Update") {
            VStack(alignment: .leading, spacing: 12) {
                if !updater.isBusy || updater.isChecking {
                    HStack {
                        Button("Check for Updates…", action: updater.checkForUpdates)
                            .disabled(updater.isBusy)
                        Spacer(minLength: 0)
                        if updater.isChecking {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel(Text("Checking for updates…"))
                        }
                    }
                }
                status
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var status: some View {
        switch updater.state {
        case .idle:
            detail("Check for updates to download the latest installer.")
        case .checking:
            detail("Checking for updates…")
        case .result(.noNewerRelease):
            detail("No newer release is available.")
        case .result(.updateAvailable(let update)):
            VStack(alignment: .leading, spacing: 10) {
                Text("Version \(update.version) is available.")
                    .font(.callout)
                HStack(spacing: 12) {
                    Button("Download & Install…") { updater.downloadAndOpen(update) }
                        .buttonStyle(.borderedProminent)
                    Link("Open Release Page", destination: update.page)
                        .font(.callout)
                }
            }
        case .downloading(_, let progress):
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    if progress.receivedBytes == 0 {
                        Text("Connecting to download…")
                    } else {
                        Text("Downloading update…")
                    }
                    Spacer(minLength: 8)
                    if let fraction = progress.fractionCompleted {
                        Text(verbatim: "\(Int(fraction * 100))%")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                }
                .font(.callout)
                ProgressView(value: progress.fractionCompleted)
                    .progressViewStyle(.linear)
                    .accessibilityLabel(Text("Downloading update…"))
                HStack(alignment: .firstTextBaseline) {
                    transferSize(progress)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                    Spacer(minLength: 8)
                    Button("Cancel", action: updater.cancelDownload)
                        .controlSize(.small)
                }
            }
        case .verifying:
            VStack(alignment: .leading, spacing: 8) {
                Text("Verifying download…")
                    .font(.callout)
                ProgressView()
                    .progressViewStyle(.linear)
                    .accessibilityLabel(Text("Verifying download…"))
                HStack {
                    detail("Checking SHA-256 integrity.")
                    Spacer(minLength: 8)
                    Button("Cancel", action: updater.cancelDownload)
                        .controlSize(.small)
                }
            }
        case .openingInstaller:
            VStack(alignment: .leading, spacing: 8) {
                Text("Opening Installer…")
                    .font(.callout)
                ProgressView().progressViewStyle(.linear)
            }
        case .installerOpened(let update):
            detail("Installer opened for version \(update.version). Follow the prompts to finish.")
        case .installing:
            VStack(alignment: .leading, spacing: 8) {
                Text("Installing update…")
                    .font(.callout)
                ProgressView()
                    .progressViewStyle(.linear)
                detail("Finish the Installer steps. OpenAirBattery will restart automatically.")
            }
        case .relaunching:
            VStack(alignment: .leading, spacing: 8) {
                Text("Installation complete. Relaunching…")
                    .font(.callout)
                ProgressView()
                    .progressViewStyle(.linear)
            }
        case .installationCancelled(let update):
            VStack(alignment: .leading, spacing: 8) {
                detail("Installation of version \(update.version) was cancelled or did not finish.")
                Button("Try Download Again") { updater.downloadAndOpen(update) }
                    .controlSize(.small)
            }
        case .installationFailed(let update):
            VStack(alignment: .leading, spacing: 8) {
                detail("Installation of version \(update.version) failed. Check Installer and try again.")
                Button("Try Download Again") { updater.downloadAndOpen(update) }
                    .controlSize(.small)
            }
        case .restartFailed(let update, let appURL):
            VStack(alignment: .leading, spacing: 8) {
                detail("Version \(update.version) was installed, but OpenAirBattery could not restart automatically.")
                Button("Open Installed Version") { updater.openInstalledApplication(appURL) }
                    .controlSize(.small)
            }
        case .installerLaunchFailed(let update, let packageURL):
            VStack(alignment: .leading, spacing: 8) {
                detail("Version \(update.version) was downloaded, but Installer could not be opened.")
                Button("Show Download in Finder") { NSWorkspace.shared.activateFileViewerSelecting([packageURL]) }
            }
        case .downloadCancelled(let update):
            VStack(alignment: .leading, spacing: 8) {
                detail("Download cancelled.")
                Button("Try Download Again") { updater.downloadAndOpen(update) }
            }
        case .downloadFailed(let update):
            VStack(alignment: .leading, spacing: 8) {
                detail("Could not download version \(update.version). Check your connection and try again.")
                Button("Try Download Again") { updater.downloadAndOpen(update) }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                detail("Could not check for updates. Try again later.")
                Link("Open Release Page", destination: ReleaseUpdateChecker.releasesPage)
                    .font(.callout)
            }
        }
    }

    private func detail(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func transferSize(_ progress: ReleasePackageDownloader.TransferProgress) -> some View {
        let received = ByteCountFormatter.string(fromByteCount: progress.receivedBytes, countStyle: .file)
        if let totalBytes = progress.totalBytes {
            let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            Text("\(received) of \(total)")
        } else if progress.receivedBytes > 0 {
            Text("\(received) downloaded")
        }
    }
}
