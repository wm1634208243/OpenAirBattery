import SwiftUI

struct UpdateSettingsView: View {
    private enum UpdateCheckState {
        case idle
        case checking
        case result(ReleaseUpdateChecker.Outcome)
        case failed
    }

    @State private var state: UpdateCheckState = .idle
    private var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }

    var body: some View {
        SGroupBox(label: "Update") {
            HStack {
                Button("Check for Updates…", action: checkForUpdates)
                    .disabled(isChecking)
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
        }
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .idle:
            Text("Updates are downloaded manually from GitHub.")
        case .checking:
            Text("Checking for updates…")
        case .result(.noNewerRelease):
            Text("No newer release is available.")
        case .result(.updateAvailable(let version, let page)):
            VStack(alignment: .leading, spacing: 4) {
                Text("Version \(version) is available.")
                Link("Open Release Page", destination: page)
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
}
