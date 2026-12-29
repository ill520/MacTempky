# MacTempky

A slim temperature bar for the edge of your Mac display. Hover to see CPU, GPU and battery readings alongside the last 24 hours of temperature history.

[**Download latest source (1.2.1)**](https://github.com/ill520/MacTempky/archive/refs/heads/main.zip) · [Install](#install) · [Compatibility](#compatibility) · [Report a Mac](https://github.com/ill520/MacTempky/issues/new?template=compatibility.yml) · [简体中文](README.md)

![MacTempky showing four live readings, the 24-hour chart and a slim bar on the right edge](docs/images/cover.png)

<sub>macOS 14+ · Swift and AppKit · No third-party dependencies · [MIT](LICENSE) · Simulated readings</sub>

## Install

> This beta ships as source. Build it once on your Mac. There is no notarized installer yet. Check [hardware coverage](#compatibility) before getting started.

1. **Prepare your Mac.** If you have neither Xcode nor Apple's Command Line Tools, open Terminal, run `xcode-select --install` and follow [Apple's instructions](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/).
2. **Download and unzip.** Download [MacTempky-main.zip](https://github.com/ill520/MacTempky/archive/refs/heads/main.zip) and unzip it. Quit any older copy of MacTempky first.
3. **Launch.** Double-click **启动.command** inside the extracted folder. Once the build finishes, look halfway down the **right edge** of the screen. The app has no main window or Dock icon. Its interface is in Simplified Chinese.

<details>
<summary>Build in Terminal or locate the finished app</summary>

Type `cd` followed by a space in Terminal, drag the extracted folder into the window and press Return. In the folder containing `build.sh`, run the following command.

```sh
./build.sh && open -g .build/release/MacTempky.app
```

Run `open -R .build/release/MacTempky.app` to reveal the app in Finder. After quitting, you can move it to Applications and launch it directly. No weekly download is required.

</details>

## Using the bar

| Action | Result |
| --- | --- |
| Hover over the bar | Preview the readings. Move away to hide them. |
| Click once, then again | Pin the panel, then collapse it. |
| Drag the bar to an edge | Snap it to the left, right, top or bottom. The location is saved. |
| Drag the open panel | Slide it along the current edge. |
| Hover over the chart | Check when the high and low occurred. |
| Right-click the bar | Check sensor status, select a display, export a diagnostic report or quit (退出). |

<p align="center"><img src="docs/images/edges.png" width="680" alt="Bar docked on each of the four screen edges at different temperatures"></p>

The windows use the space available around the Dock and menu bar. An auto-hidden Dock may briefly cover the bar when it appears.

## What the display means

The app polls AppleSMC about once per second, without elevated privileges. Sensor keys use an undocumented format. The tested profile includes up to 68 CPU, 12 GPU, 3 battery and 58 other channels. Averages are per channel. Multiple channels may reflect the same sensor. The battery value is the highest eligible battery reading. The headline includes every eligible component, so it can exceed all four displayed values.

A gray cross means neither CPU nor GPU currently has a valid reading. A corroborated battery value can still appear in the panel. 不可用 means unavailable. 部分测点 means partial coverage. 实验最高 indicates experimental assignment. The bar fills upwards or from left to right and saturates at 130°C. The color transitions from yellow and orange to vivid red at 90°C and purple at 100°C. The lightning effect starts at 100°C. All colors and effects are visual cues only.

A separate local worker handles sensor access, so Activity Monitor may show two processes. If a request stalls for about two seconds, the UI clears stale values and attempts to restart the worker. Repeated failures increase the retry delay. After twelve consecutive samples without CPU or GPU readings, the worker waits ten seconds before rediscovering channels.

The chart shows up to 24 hours of sampled peaks using the bar's temperature colors. It starts with a one-minute axis and grows as data accumulates. Hover for time on the horizontal axis and temperature on the vertical axis. The cursor follows the smoothed curve and snaps to the recorded high and low.

The chart estimates missing intervals, including restarts, short disruptions and the edges of the visible range. Hover shows ≈ for estimates. A moon marks wider confirmed sleep intervals only. The curve uses battery readings from within each gap first, then the rolling 24-hour battery median with a 1.5°C reduction for confirmed sleep. Battery references are sampled at most once a minute and kept in memory only. Without battery data the curve interpolates between readings or extends the closest reading at the edge. When no sensor data is available the chart waits for a reading. Estimates never replace live readings, affect recorded extrema or enter the history database.

The vertical scale stays fixed from −10°C to 130°C with a midpoint at 60°C. Higher readings appear at the top of the plot. The peak label and local history keep the actual value.

MacTempky stores screen preferences and a local SQLite history of timestamps, bar temperatures and breaks in the line. It saves about every 30 seconds, on sleep and on normal exit. Expired samples are excluded from display and deleted at startup and on save. If saving fails, 未存盘 indicates that recent samples are only in memory. There are no network calls. Diagnostic reports exclude temperature history and personal identifiers.

## Compatibility

- **Tested** on a 13-inch MacBook Air (M3, 2024, Mac15,12) running macOS 27.0.1.
- **Experimental** detection on other Apple M1–M5 Macs. Sensor availability and assignment vary. Intel Core and Xeon Macs have a separate experimental path with no hardware verification. Unidentified Macs are unsupported.
- The minimum deployment target is macOS 14. Build targets are 14, 15, 26 and 27 for arm64 and 14, 15 and 26 for x86_64. Runtime coverage is limited to the tested machine above.

Please [report your Mac](https://github.com/ill520/MacTempky/issues/new?template=compatibility.yml) even if everything works. Issues are public. Omit serial numbers, usernames, local paths, temperature databases and full system reports.

## Development

The default build targets the current architecture. Use `./build.sh --universal` for both architectures. Both builds use the hardened runtime and an ad hoc signature for local use. Run `./test.sh` for offline tests or `./test.sh --live` for real readings and simulated interactions. See [compatibility and testing](COMPATIBILITY.md) for the full test matrix.
