# OpenAirBattery

[English](README.md) | **简体中文**

在 Mac 的菜单栏、程序坞和小组件里查看你所有设备的电量：Mac、iPhone、iPad、Apple Watch、AirPods、Magic 配件，以及第三方蓝牙键盘和鼠标。

![预览](img/preview.png)

OpenAirBattery 是 [AirBattery](https://github.com/lihaoyun6/AirBattery)（作者 lihaoyun6）的社区维护版本，与原作者没有关联，也未获得原作者的背书。原始项目的全部功劳属于原作者。

## 相对 AirBattery 的改动

- 修复应用运行时每秒产生两条内核 `EXC_GUARD` 日志的问题（[上游 #207](https://github.com/lihaoyun6/AirBattery/issues/207)）。
- 修复设备列表的并发问题，该问题会导致设备重复显示和唤醒后崩溃（[#111](https://github.com/lihaoyun6/AirBattery/issues/111)、[#124](https://github.com/lihaoyun6/AirBattery/issues/124)、[#128](https://github.com/lihaoyun6/AirBattery/issues/128)）。
- 修复开启“发现更多 BLE 设备”后，每个扫描周期都重新连接没有电量服务的设备，导致 Mac 无法进入睡眠的问题（[#132](https://github.com/lihaoyun6/AirBattery/issues/132)）。
- 电量数值限制在 0–100（[#76](https://github.com/lihaoyun6/AirBattery/issues/76)）。
- 使用新的 Bundle ID（`com.wm1634208243.OpenAirBattery*`）和 URL scheme（`openairbattery://`），可以和 AirBattery 同时安装。
- 使用本项目自己的 Sparkle 更新源和签名密钥。在发布第一个版本之前，自动更新检查处于关闭状态。

这些修复也已提交给上游：[lihaoyun6/AirBattery#226](https://github.com/lihaoyun6/AirBattery/pull/226)。

## 系统要求

上游支持 macOS 11 及以上版本。本仓库未修改工程文件中的部署目标，但当前版本的 Xcode 已无法构建 macOS 11，所以从源码构建需要 macOS 12 或更高版本。

## 从源码构建

```bash
./scripts/build.sh
```

构建产物位于 `build/DerivedData/Build/Products/Release/`，默认使用临时签名。临时签名适合快速测试，但每次重新构建后系统都会把它当作另一个应用，需要重新授予权限。

如果希望在自己的 Mac 上保持稳定的身份，可以在“钥匙串访问”里创建一张自签名的代码签名证书（证书助理 → 创建证书 → 类型选“代码签名”，然后将其信任为代码签名），再把证书名传给脚本：

```bash
CODE_SIGN_IDENTITY="我的证书名" ./scripts/build.sh
```

使用自签名证书时，应用需要 `com.apple.security.cs.disable-library-validation` 权限，`AirBattery/AirBattery.entitlements` 中已经设置：自签名证书没有 Team ID，否则系统会拒绝加载内嵌的 Sparkle 框架。如果改用 Apple 开发者证书签名，请去掉这个权限。

自签名或临时签名的应用只在构建它的那台 Mac 上受信任。要分发给其他人，需要付费的 Apple 开发者账号（Developer ID 签名并公证）。

## 许可证

GNU Affero 通用公共许可证第 3 版，见 [LICENSE](LICENSE)。分发本应用或其修改版本时，必须以相同的许可证提供对应的源代码。
