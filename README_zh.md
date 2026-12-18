# OpenAirBattery

[English](README.md) | **简体中文**

在 Mac 的菜单栏、程序坞和小组件里查看你所有设备的电量，包括 Mac、iPhone、iPad、Apple Watch、AirPods、Magic 配件，以及第三方蓝牙键盘和鼠标。

![大尺寸小组件渲染预览](img/openairbattery-widget.png)

预览由测试样例渲染，实际小组件背景跟随 macOS 宿主。

OpenAirBattery 是 [AirBattery](https://github.com/lihaoyun6/AirBattery)（作者 lihaoyun6）的社区维护版本，与原作者没有关联，也未获得原作者的背书。原始项目的全部功劳属于原作者。

## 相对 AirBattery 的改动

- 修复应用运行时每秒产生两条内核 `EXC_GUARD` 日志的问题（[上游 #207](https://github.com/lihaoyun6/AirBattery/issues/207)）。
- 修复设备列表的并发问题，该问题会导致设备重复显示和唤醒后崩溃（[#111](https://github.com/lihaoyun6/AirBattery/issues/111)、[#124](https://github.com/lihaoyun6/AirBattery/issues/124)、[#128](https://github.com/lihaoyun6/AirBattery/issues/128)）。
- 修复开启“发现更多 BLE 设备”后，每个扫描周期都重新连接没有电量服务的设备，导致 Mac 无法进入睡眠的问题（[#132](https://github.com/lihaoyun6/AirBattery/issues/132)）。
- 电量数值限制在 0–100（[#76](https://github.com/lihaoyun6/AirBattery/issues/76)）。
- 对于 `pmset -g accps -xml` 能报告的耳机，以它当前列出的部件和电量为准，蓝牙缓存不会重新添加已消失的单耳。读取失败时最多保留上次报告 30 秒，未获得附件电源报告的耳机继续使用蓝牙备用数据源。
- 不同来源的设备名称仅在首尾空格上有差异时合用同一条记录，保留已有名称以兼容提醒和置顶设置。
- 菜单弹窗和大尺寸小组件共用常规系统字体（设备名 11 pt、百分比 10 pt）、校准后的系统图标、百分比列及电池图形。大尺寸小组件使用六个行位，分隔线延伸到右边缘，设备较多时适配八行。颜色跟随宿主外观。尚未达到完整像素一致，也未在真实小组件宿主中验证完全一致。列表仍可显示 iPhone 等附加设备，因此不保证与系统电池小组件完全一致。
- “屏蔽设备”设置直接列出已扫描设备的图标和电量，勾选即可屏蔽，白名单模式下勾选表示允许显示。已有名单即使暂无近期数据也会保留，并支持手动输入名称，不增加设备扫描频率。
- 使用独立的 Bundle ID（`com.wm1634208243.OpenAirBattery*`），可以和 AirBattery 同时安装。目前仍注册上游的 `airbattery://` URL scheme，两者同时安装时可能出现 URL 处理冲突。
- “设置 → 通用 → 检查程序更新”仅在点击时查询 GitHub 最新正式版。发现新版本后，点“下载并安装”会将通用 PKG 下载到“下载”文件夹、校验 SHA-256，并打开安装器。仍需在 macOS 中确认并完成安装；应用不会在后台检查或静默安装。此功能从 v1.6.11 开始提供，旧版本需要先手动升级一次。
- 从 v1.6.14 起，更新面板提供原生下载进度条、百分比和已下载大小，并显示连接、校验及打开安装器状态。支持取消和重试。服务器未提供总大小时显示已下载字节数与不定进度条。进度由下载事件驱动并限频刷新，切换设置页面后继续保留下载状态。
- 从 v1.6.15 起，内置 PKG 更新流程会等待安装完成、校验已安装版本、启动新实例，然后退出旧进程。安装取消、失败或权限受限时会保留当前应用继续运行。

最初的性能和并发修复已提交给上游 [lihaoyun6/AirBattery#226](https://github.com/lihaoyun6/AirBattery/pull/226)。

## 极致省电模式

v1.6.13 新增“设置 → 通用 → 省电 → 极致省电模式”，默认关闭。开启后，本机使用电池或 UPS 供电时，暂停设备电量采集、蓝牙/BLE 与 iOS 扫描、定时刷新、小组件刷新请求和 Nearcast 同步，并停止正在执行的采集子进程及 BLE 连接。缓存电量继续显示，同时标注暂停状态和最后更新时间。

接通外部电源后，在系统已解锁且屏幕唤醒时自动恢复已启用的功能。满电或系统暂停充电仍视为外部电源供电。应用保留少量驻留资源和电源切换通知监听，以便自动恢复，因此仍有少量能耗。开关选择会跨重启保存。

## 下载与安装

从 [GitHub Releases](https://github.com/wm1634208243/OpenAirBattery/releases/latest) 下载 `OpenAirBattery-1.6.15-universal.pkg`，打开后按安装器提示将应用安装到“应用程序”。无需手动解压。通用 ZIP 仍作为备用下载提供。本次发布说明提供[中英文版本](docs/releases/v1.6.15.md)，维护者为 [wm1634208243](https://github.com/wm1634208243)。

公开 PKG 安装包未签名，应用使用临时签名，二者均**未经 Apple 公证**。macOS 可能对安装包或应用显示安全提示。核对下载和源码后，如系统提供相关选项，可在“系统设置 → 隐私与安全性”中对相应项目单独选择“仍要打开”，保留全局系统安全保护。本机自签名开发证书不会上传到 GitHub。

将 Release 附件下载到同一目录后，运行 `shasum -a 256 -c SHA256SUMS.txt` 核对完整性。`SOURCE.txt` 标明源码提交，对应源码也可从每个 Release 的 GitHub 源码归档下载。

## 系统要求

上游支持 macOS 11 及以上版本。本仓库未修改工程文件中的部署目标，但当前版本的 Xcode 已无法构建 macOS 11，所以当前构建产物需要 macOS 12 或更高版本。通用包包含 Apple Silicon 和 Intel 两种架构。本机运行验证覆盖 macOS 26 上的 Apple Silicon，尚未验证 Intel 和 macOS 12 的实际运行兼容性。源码构建还需要 Xcode 和 macOS SDK。

## 从源码构建

```bash
./scripts/build.sh
```

构建产物位于 `build/DerivedData/Build/Products/Release/`，默认使用临时签名。临时签名适合快速测试，重新构建后可能需要重新授予权限。

如果希望在自己的 Mac 上保持稳定的身份，可以在“钥匙串访问”里创建一张自签名的代码签名证书（证书助理 → 创建证书 → 类型选“代码签名”，然后将其信任为代码签名），再用以下命令把证书名传给脚本。

```bash
CODE_SIGN_IDENTITY="我的证书名" ./scripts/build.sh
```

自签名和临时签名均不具备 Apple 验证的发布者身份，公开下载可能需要手动允许启动。Developer ID 签名和公证需要 Apple 开发者账号，本次发布未配置。

构建脚本生成 `arm64` 和 `x86_64` 两种架构，并使用仓库锁定的 Swift 包版本。构建后运行 `./scripts/package-release.sh`，可校验签名和二进制架构，并生成 ZIP、PKG 安装包及校验值，产物位于 `build/release/`。PKG 未签名且未经公证。在同一构建目录中切换签名身份时，先清理 Xcode 构建产物再重新构建。

## GitHub 构建与发布

[Build and Release](https://github.com/wm1634208243/OpenAirBattery/actions/workflows/release.yml) 会运行电量数据源、界面和更新检查，构建通用应用，验证包内签名与二进制架构，并上传 PKG 安装包、ZIP、许可证、源码引用及 SHA-256 校验值。构建日志和界面样例作为诊断附件保留。

推送 `main`、提交 PR 或手动运行工作流会生成构建附件。推送 `v*` 标签会在全部检查通过后发布 GitHub Release。手动运行工作流并填写标签，可以为已有 Release 补传新的打包附件。标签必须与应用版本一致，并在 `docs/releases/<标签>.md` 中提供双语发布说明。云端使用临时签名，不导入私有签名密钥。

从 v1.6.7 或更早版本升级时，请直接从 GitHub 下载本次发布。旧版的 Sparkle 按钮无法检测到本次更新。

## 更新检查回归测试

在 macOS 上运行 `python3 scripts/test-release-updates.py`，可验证版本比较、HTTP 和网络故障、字节进度、刷新限频、取消与重试及更新界面状态。测试使用预设响应和临时本地 HTTP 服务，中英文深浅色更新预览位于 `build/update-preview/snapshots/`。加上 `--live` 可额外验证真实的 GitHub 接口。

## 电量数据源回归检查

运行 `python3 scripts/test-battery-sources.py`，可在不启动应用的情况下检查附件解析、单耳报告、旧数据处理、备用数据源行为及黑白名单选择逻辑。还会模拟扫描器和供电切换，验证省电模式启停，并实际验证采集子进程终止、计时器取消订阅及本机当前供电来源。真实充电器拔插和设备恢复需要另行运行验证。

## 界面回归检查

在 macOS 上运行 `python3 scripts/test-device-presentation.py`，可检查共享设备行与电池尺寸，并生成 2× 浅色、深色样例，覆盖长设备名、八台设备和充电状态。图片位于 `build/ui-refinement/snapshots/`。样例不包含真实小组件宿主的壁纸与材质效果。

将四设备参考样例与提供的 688×688 系统截图对比，可运行以下命令。需要 Pillow，截图只保留在本地，不会随应用发布。

```bash
python3 scripts/compare-widget-reference.py \
  --reference /absolute/path/to/system-widget.png \
  --render build/ui-refinement/snapshots/large-widget-reference-dark@2x.png
```

`build/pixel-alignment/comparison/` 中会生成并排图、前景叠加图、差异蒙版，以及逐项边界和交并比测量。对比区域覆盖四个设备名、两个百分比、四个设备图标、单耳标记及两个电池填充。这些前景阈值测量不包含壁纸、宿主着色、电池轮廓、分隔线和玻璃材质，不能据此认定完整彩色图像像素一致。

## 许可证

GNU Affero 通用公共许可证第 3 版，见 [LICENSE](LICENSE)。分发本应用或其修改版本时，必须以相同的许可证提供对应的源代码。
