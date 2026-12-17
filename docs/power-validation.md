# Power and resource validation / 耗电与资源验证

This guide provides a repeatable **manual** comparison for OpenAirBattery. Automated regression tests verify behavior and polling policy; they do not measure battery life or prove a power reduction.

本文档用于可重复的**手动**对比。自动化回归测试只验证行为和轮询策略，不会测量真实续航，也不能证明耗电已经降低。

## Compare before and after / 优化前后对比

1. Use the same Mac, macOS version, power source, connected accessories, and display settings. Close unrelated high-load apps and let the Mac settle for five minutes.
2. Record the OpenAirBattery version/commit and settings, especially Bluetooth, HID, BLE, iDevice, Dock, and Nearcast discovery.
3. In **Activity Monitor → Energy**, observe OpenAirBattery for a fixed 15-minute idle interval. Record Energy Impact, 12 hr Power, CPU time, and process wakeups if available. Repeat once with the menu open for five minutes, then once while the screen is locked/asleep.
4. For deeper diagnosis, launch **Instruments → Energy Log**, select OpenAirBattery, and capture the same idle and menu-open intervals. Save the traces; compare equivalent intervals, not a single instantaneous Energy Impact value.
5. Repeat each interval at least three times and compare medians. Note accessory count and whether the app was showing a Dock tile, because both can change work performed.
6. Confirm functionality after each run: menu-open refresh, Mac battery updates, Bluetooth accessory updates, HID wake/connect updates, iDevice discovery when enabled, and no background scans while locked/asleep.

1. 使用同一台 Mac、macOS 版本、电源状态、已连接配件和显示设置。关闭无关高负载应用，等待系统空闲五分钟。
2. 记录 OpenAirBattery 版本/提交号及设置，尤其是蓝牙、HID、BLE、iDevice、Dock 和 Nearcast 扫描选项。
3. 在**活动监视器 → 能源**中观察固定 15 分钟的空闲时段，记录 Energy Impact、12 小时电量、CPU 时间和进程唤醒次数（若可用）。再分别测量菜单打开五分钟，以及锁屏/屏幕休眠时的表现。
4. 需要深入分析时，打开 **Instruments → Energy Log**，选择 OpenAirBattery，录制相同的空闲和菜单打开时段并保存 trace。对比相同条件下的完整区间，不要只比较某一刻的 Energy Impact。
5. 每个时段至少重复三次，比较中位数。记录配件数量以及是否显示 Dock 图标，因为它们会影响工作量。
6. 每轮结束都验证功能：菜单打开时刷新、本机电量更新、蓝牙配件更新、HID 唤醒/连接更新、启用时的 iDevice 扫描，以及锁屏/休眠时不进行后台扫描。

## Interpretation / 结果解读

- Keep macOS version, connected devices, settings, and test duration identical. Prefer CPU time and wakeups alongside Energy Impact; Energy Impact is an estimate and may fluctuate.
- The expected effect of feature-aware polling is avoiding scheduled work for disabled scanners. It does not guarantee a measurable battery-life change on every Mac.
- Do not treat one short run, a build/test pass, or a lower instantaneous score as proof of improved battery life. Report the measured interval and conditions.

- 保持 macOS 版本、连接设备、设置和测试时长一致。除 Energy Impact 外也记录 CPU 时间和唤醒次数；Energy Impact 是估算值，可能波动。
- 按功能启停轮询的预期效果是避免已关闭扫描器仍定时运行；不保证每台 Mac 都能测出续航差异。
- 单次短测、构建/测试通过或瞬时分数下降，都不能证明续航改善。汇报时应同时注明测量时段和条件。
