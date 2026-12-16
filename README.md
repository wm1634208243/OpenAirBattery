# OpenAirBattery

**English** | [简体中文](README_zh.md)

Battery levels of all your devices on the Mac menu bar, Dock and widgets: your Mac, iPhone, iPad, Apple Watch, AirPods, Magic accessories and third-party Bluetooth keyboards and mice.

![Preview](img/preview.png)

OpenAirBattery is a community-maintained fork of [AirBattery](https://github.com/lihaoyun6/AirBattery) by lihaoyun6. It is **not** affiliated with or endorsed by the original author. All credit for the original work goes to the author of AirBattery.

## Differences from AirBattery

- Fixed a kernel `EXC_GUARD` log that was emitted twice per second while the app was running ([upstream #207](https://github.com/lihaoyun6/AirBattery/issues/207)).
- Fixed a concurrency bug in the device list that could cause duplicate rows and crashes after wake ([#111](https://github.com/lihaoyun6/AirBattery/issues/111), [#124](https://github.com/lihaoyun6/AirBattery/issues/124), [#128](https://github.com/lihaoyun6/AirBattery/issues/128)).
- Fixed "Discover more BLE devices" reconnecting to peripherals without a battery service on every scan cycle, which kept the Mac from sleeping ([#132](https://github.com/lihaoyun6/AirBattery/issues/132)).
- Battery levels are clamped to 0–100 ([#76](https://github.com/lihaoyun6/AirBattery/issues/76)).
- New bundle identifiers (`com.wm1634208243.OpenAirBattery*`) and URL scheme (`openairbattery://`), so it can be installed next to AirBattery.
- Own Sparkle update feed and signing key. Automatic update checks are off until a release is published.

These fixes have also been submitted upstream as [lihaoyun6/AirBattery#226](https://github.com/lihaoyun6/AirBattery/pull/226).

## Requirements

- macOS 12 or later (upstream supports macOS 11; the project file is unchanged, but current Xcode versions cannot build for 11).
- Xcode with the macOS SDK, to build from source. There is no prebuilt release yet.

## Building

```bash
./scripts/build.sh
```

This produces an ad-hoc signed app under `build/DerivedData/Build/Products/Release/`. An ad-hoc signature is fine for a quick test, but macOS treats every rebuild as a different app, so permissions have to be granted again.

For a stable identity on your own Mac, create a self-signed code signing certificate (Keychain Access → Certificate Assistant → Create a Certificate → type "Code Signing", then trust it for code signing) and pass its name:

```bash
CODE_SIGN_IDENTITY="My Certificate Name" ./scripts/build.sh
```

With a self-signed certificate the app needs the `com.apple.security.cs.disable-library-validation` entitlement, which is already set in `AirBattery/AirBattery.entitlements`: the certificate has no Team ID, and macOS would otherwise refuse to load the embedded Sparkle framework. Remove that entitlement if you sign with an Apple Developer certificate.

Apps signed with a self-signed certificate or ad-hoc are only trusted on the Mac that built them. Distributing to other people requires a paid Apple Developer account (Developer ID + notarization).

## License

GNU Affero General Public License v3.0, see [LICENSE](LICENSE). If you distribute this app or a modified version, you must provide the corresponding source code under the same license.
