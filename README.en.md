# MacTempky

A slim temperature indicator for any edge of a Mac display. The bar tracks the highest valid reading in the current sample. Hover to see CPU average, CPU peak, GPU average and battery temperature.

[简体中文](README.md) · [Compatibility and testing](COMPATIBILITY.md) · [MIT license](LICENSE)

## Compatibility

- **Tested** on a 13-inch MacBook Air (M3, 2024, Mac15,12) running macOS 27.0.1.
- **Experimental** detection on other Apple M1–M5 Macs. Sensor availability and assignment vary. Intel Core and Xeon Macs have a separate experimental path with no hardware verification. Unidentified Macs are unsupported.
- The minimum deployment target is macOS 14. Build targets are 14, 15, 26 and 27 for arm64 and 14, 15 and 26 for x86_64. Runtime coverage is limited to the tested machine above.

## Run

1. Install Apple's command line developer tools if needed. From the project folder, run `./build.sh` and then `open -g .build/release/MacTempky.app`. Quit older copies first. The default build targets the current architecture. Use `./build.sh --universal` for both architectures. Both builds use hardened runtime and an ad hoc signature for local use.
2. Find the thin bar on the right edge of the screen. There is no main window or Dock icon. Hover to preview, click to pin, click again to collapse. Drag the bar to any edge and release to snap. The bar turns horizontal at the top and bottom and remembers its position. Dragging the detail panel moves it along the current edge. Both windows stay inside the system work area. An auto-hidden Dock can briefly cover the bar when revealed. Right-click to switch screens or quit.
3. The interface is in Simplified Chinese. Choose 退出 to quit. Right-click and choose 导出兼容性报告… to save an optional JSON report. Review the file before sharing it.

## What the display means

The app polls AppleSMC about once per second, without elevated privileges. Sensor keys use an undocumented format. The tested profile includes up to 68 CPU, 12 GPU, 3 battery and 58 other channels. Averages are per channel. Multiple channels may reflect the same sensor. The battery value is the highest eligible battery reading. The headline includes every eligible component, so it can exceed all four displayed values.

A gray cross means neither CPU nor GPU currently has a valid reading. A corroborated battery value can still appear in the panel. 不可用 means unavailable. 部分测点 means partial coverage. 实验最高 indicates experimental assignment. The bar fills upwards or from left to right and saturates at 130°C. A clipped lightning effect activates above 80°C. Neither threshold represents a system thermal alert.

A separate local worker handles sensor access, so Activity Monitor may show two processes. If a request stalls for about two seconds, the UI clears stale values and attempts to restart the worker. Repeated failures increase the retry delay. After twelve consecutive samples without CPU or GPU readings, the worker waits ten seconds before rediscovering channels.

The chart shows up to 24 hours of sampled peaks using the bar's temperature colors. It starts with a one-minute axis and grows as data accumulates. Dense samples are averaged for display while the actual high and low points remain visible. Hover over the chart for their times. Gaps indicate missing samples, sleep or time outside the app.

The vertical scale stays fixed from −10°C to 130°C with a midpoint at 60°C. Higher readings appear at the top of the plot. The peak label and local history keep the actual value.

MacTempky stores screen preferences and a local SQLite history of timestamps, bar temperatures and breaks in the line. It saves about every 30 seconds, on sleep and on normal exit. Expired samples are excluded from display and deleted at startup and on save. If saving fails, 未存盘 indicates that recent samples are only in memory. There are no network calls. Diagnostic reports exclude temperature history and personal identifiers.

Run `./test.sh` for offline tests. See [Compatibility](COMPATIBILITY.md) for device and deployment-target checks.
