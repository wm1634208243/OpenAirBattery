# OpenAirBattery

**English** | [简体中文](README_zh.md)

Battery levels of all your devices on the Mac menu bar, Dock and widgets, including your Mac, iPhone, iPad, Apple Watch, AirPods, Magic accessories and third-party Bluetooth keyboards and mice.

![Rendered large-widget preview](img/openairbattery-widget.png)

Preview rendered from test fixtures. The live widget background follows its macOS host.

OpenAirBattery is a community-maintained fork of [AirBattery](https://github.com/lihaoyun6/AirBattery) by lihaoyun6. It is **not** affiliated with or endorsed by the original author. All credit for the original work goes to the author of AirBattery.

## Differences from AirBattery

- Fixed a kernel `EXC_GUARD` log that was emitted twice per second while the app was running ([upstream #207](https://github.com/lihaoyun6/AirBattery/issues/207)).
- Fixed a concurrency bug in the device list that could cause duplicate rows and crashes after wake ([#111](https://github.com/lihaoyun6/AirBattery/issues/111), [#124](https://github.com/lihaoyun6/AirBattery/issues/124), [#128](https://github.com/lihaoyun6/AirBattery/issues/128)).
- Fixed "Discover more BLE devices" reconnecting to peripherals without a battery service on every scan cycle, which kept the Mac from sleeping ([#132](https://github.com/lihaoyun6/AirBattery/issues/132)).
- Battery levels are clamped to 0–100 ([#76](https://github.com/lihaoyun6/AirBattery/issues/76)).
- Headphones reported by `pmset -g accps -xml` use its current parts and battery levels. Cached Bluetooth records cannot restore a missing earbud. On read failure, the last report is kept for up to 30 seconds. Headphones without an accessory report retain the Bluetooth fallback.
- Device names differing only in leading or trailing whitespace share one record while existing names used by alerts and pinned devices are preserved.
- Menu popovers and the large widget share regular system typography (11 pt names and 10 pt percentages), calibrated system symbols, percentage columns, and a single battery glyph. The large widget uses six row slots with separators that extend to its edge, adapting to eight slots when needed. Colors follow the host appearance. Full pixel parity with Apple’s widget has not been achieved or verified in the live widget host. The list can include additional devices such as an iPhone, so it may differ from Apple's Batteries widget.
- Blocklist settings show scanned devices with icons and battery levels. Check to block, or check to allow in allowlist mode. Saved names remain available without recent scan data, and manual name entry is supported. The chooser reuses existing scans.
- Separate bundle identifiers (`com.wm1634208243.OpenAirBattery*`) allow installation alongside AirBattery. The inherited `airbattery://` URL scheme is still registered, so URL handling can overlap when both apps are installed.
- Settings → General → Check for Updates queries the latest stable GitHub Release only when clicked. Select **Download & Install** to download the universal PKG to Downloads, verify its SHA-256 digest, and open Installer. You must approve and complete installation in macOS; there are no background checks or silent installs. This feature is available starting in v1.6.11; earlier versions must be upgraded manually once.
- From v1.6.14, the update panel shows a native download progress bar, percentage and transferred size, with connection, verification and Installer-opening states. Downloads can be canceled and retried. Without a server-provided size, it shows transferred bytes with an indeterminate bar. Progress reporting is event-driven and throttled, and continues across settings-page changes.
- From v1.6.15, the built-in PKG update flow waits for installation, verifies the installed app version, launches the new instance and then exits the old process. Canceled, failed or permission-blocked installations leave the current app running.

The original performance and concurrency fixes were submitted upstream as [lihaoyun6/AirBattery#226](https://github.com/lihaoyun6/AirBattery/pull/226).

## Extreme Power Saving Mode

Version 1.6.13 adds **Settings → General → Power Saving → Extreme Power Saving Mode**, disabled by default. When enabled, battery or UPS power pauses device battery collection, Bluetooth/BLE and iOS scans, refresh timers, widget reload requests and Nearcast. Active collection subprocesses and BLE connections are stopped. Cached readings remain visible with a pause notice and their last update time.

External power automatically restores enabled features when the Mac is unlocked and its display is awake. A full battery or paused charging still counts as external power. The app keeps a small resident process and a power-source change listener for automatic recovery. This mode does not promise zero energy use. The toggle is saved across launches.

## Download and install

Download `OpenAirBattery-1.6.15-universal.pkg` from [GitHub Releases](https://github.com/wm1634208243/OpenAirBattery/releases/latest), open it, and follow Installer to place the app in Applications. No manual archive extraction is needed. The universal ZIP remains available as an alternative. Release notes are available in [English and Chinese](docs/releases/v1.6.15.md). Maintained by [wm1634208243](https://github.com/wm1634208243).

Public PKG installers are unsigned. The app uses an ad-hoc signature. Neither is **notarized by Apple**, so macOS may show security warnings for the installer or app. After checking the source and download, use the per-item Open Anyway option in System Settings → Privacy & Security if macOS offers it. Keep system-wide security protection enabled. Self-signed local development certificates are never uploaded to GitHub.

To verify a download, put the release assets in the same directory and run `shasum -a 256 -c SHA256SUMS.txt`. `SOURCE.txt` identifies the source commit. The corresponding source is also available from each release's GitHub source archives.

## Requirements

- macOS 12 or later (upstream supports macOS 11, but this build script targets macOS 12).
- Universal releases contain Apple Silicon and Intel binaries. Local runtime validation covers Apple Silicon on macOS 26. Intel and macOS 12 runtime compatibility have not been verified.
- Xcode with the macOS SDK to build from source.

## Building

```bash
./scripts/build.sh
```

This produces an ad-hoc signed app under `build/DerivedData/Build/Products/Release/`. Rebuilds with an ad-hoc signature can require permissions to be granted again.

For a stable identity on your own Mac, create a self-signed code signing certificate (Keychain Access → Certificate Assistant → Create a Certificate → type "Code Signing", then trust it for code signing) and pass its name using the following command.

```bash
CODE_SIGN_IDENTITY="My Certificate Name" ./scripts/build.sh
```

Ad-hoc and self-signed signatures do not establish Apple-verified publisher trust. Public downloads can require manual approval. Developer ID signing and notarization require an Apple Developer account and are not configured for this release.

The build script produces both `arm64` and `x86_64` slices and uses the checked-in Swift package versions. To verify signatures and architectures, create a ZIP and PKG installer, and write checksums, run `./scripts/package-release.sh` after building. Files are written to `build/release/`. The PKG is unsigned and is not notarized. When switching signing identities in an existing build directory, clean the Xcode build products before rebuilding.

## GitHub builds and releases

[Build and Release](https://github.com/wm1634208243/OpenAirBattery/actions/workflows/release.yml) runs the battery-source, presentation, and update checks, builds the universal app, verifies bundled signatures and binary architectures, and uploads both a PKG installer and ZIP, license, source reference and SHA-256 checksums. Build logs and rendered UI fixtures are retained as diagnostic artifacts.

Pushes to `main`, pull requests and manual workflow runs build artifacts without publishing a release. A `v*` tag also publishes a GitHub Release after all checks succeed. To add new packaging assets to an existing release, manually run the workflow with its release tag. The tag must match the app version and have bilingual notes at `docs/releases/<tag>.md`. Builds use an ad-hoc signature without importing private signing keys.

If you are upgrading from v1.6.7 or earlier, download this release directly from GitHub. The old Sparkle button cannot detect it.

## Update regression checks

Run `python3 scripts/test-release-updates.py` on macOS to verify version comparison, HTTP and network failures, byte progress, throttling, cancellation/retry and updater UI states. Tests use scripted responses and a temporary loopback HTTP server. English/Chinese light/dark update previews are written to `build/update-preview/snapshots/`. Add `--live` to also test the real GitHub endpoint.

## Battery source regression checks

Run `python3 scripts/test-battery-sources.py` to check accessory parsing, single-earbud reports, stale-data handling, fallback behavior, and blocklist/allowlist selection without launching the app. It also tests power-saving pause/resume with simulated scanners and power transitions, actual collector-process cancellation, timer disconnection, and the current Mac power-source reading. Physical charger unplug/replug and real-device recovery require a separate runtime check.

## Presentation checks

Run `python3 scripts/test-device-presentation.py` on macOS to check the shared row and battery geometry and render 2× light/dark fixtures, including long names, eight devices, and charging states. Images are written to `build/ui-refinement/snapshots/`. These fixtures do not reproduce the live widget host’s wallpaper or materials.

To compare the four-device reference fixture with a supplied 688×688 screenshot, run the following command. Pillow is required. The screenshot stays local and is not bundled with the app.

```bash
python3 scripts/compare-widget-reference.py \
  --reference /absolute/path/to/system-widget.png \
  --render build/ui-refinement/snapshots/large-widget-reference-dark@2x.png
```

The output in `build/pixel-alignment/comparison/` includes a side-by-side image, a foreground overlay, a difference mask, and per-element bounds and intersection-over-union measurements. Comparison regions cover the four names, two percentages, four device icons, the earbud badge, and two battery fills. These thresholded foreground measurements exclude wallpaper, host tint, battery outlines, separators, and glass materials. They do not establish full-color pixel parity.

## License

GNU Affero General Public License v3.0, see [LICENSE](LICENSE). If you distribute this app or a modified version, you must provide the corresponding source code under the same license.
