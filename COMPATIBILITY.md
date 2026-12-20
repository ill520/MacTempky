# 兼容性与复测 / Compatibility and testing

## 支持级别 / Support levels

| 范围 / Scope | 状态 / Status |
|---|---|
| Mac15,12 · Apple M3 · macOS 27.0.1 | 真机通过 / Tested on hardware |
| 其他 M1–M5 Mac / Other M1–M5 Macs | 实验性 / Experimental |
| Intel、未识别机型 / Intel or unidentified Mac | 暂不支持 / Unsupported |
| macOS 14.0、15.0、26.0、27.0 | arm64 编译与链接通过 / Build and link passed |
| macOS 13 及以前 / Earlier releases | 低于最低部署版本 / Below the deployment target |

编译和测试使用 Apple Swift 6.4、macOS SDK 27.0。所有测试程序均在 macOS 27.0.1 执行。每个旧版本、每款机型都需要单独验证，尤其是休眠恢复、外接屏和温度键分组。

All test binaries ran on macOS 27.0.1. Changing the deployment target does not emulate another OS. Test older OS releases on actual hardware, especially sleep, external displays and sensor grouping.

## 规则 / Rules

Mac15,12 使用按键名验证的固定范围。其他受支持芯片仅枚举可识别的温度候选键，最多检查 8192 个索引、1024 个温度候选。仅采用 4 字节浮点数据。Tp、Te 与 Tg 作为候选组，要求至少连续三轮读数在 5–160°C 内、相对首次值变化至少 0.05°C，且同组另一条符合条件的读数与其相差不超过 25°C。通过后保留独立热点，不再对极值做组间平均。缺测或越界需重新校验。

所有机型的非电池测点只接收 5–160°C。电池只检查 TB0T、TB1T、TB2T，要求 1–85°C，优先与系统电池温度相差不超过 3°C。没有有效参考值时，要求同一对电池键连续三轮相差不超过 3°C。其他未确认的部件不计入实验模式。规则用于降低误判，不能证明芯片内部传感器的位置与校准精度。

完整校验要求同时取得 CPU、GPU 和应有的电池读数。无电池的台式机无需电池读数。右键诊断区分部分可用、测点校验超时和读取超时。采样子进程的响应上限为 64 KiB。超时后不会复用旧值，若两个旧进程均未能退出则暂停创建新进程，等待资源释放。

For experimental profiles, only four-byte floating-point readings are considered. CPU and GPU candidates must vary and agree with a peer after at least three consecutive valid samples. Battery keys must match a system reference or agree with one another over three samples. Unclassified readings are omitted. These checks are heuristics, not independent calibration. No experimental profile automatically becomes verified.

## 测试命令 / Checks

| 命令 / Command | 覆盖 / Coverage |
|---|---|
| `./build.sh` | 本地构建和签名 / Local build and ad hoc signature |
| `./test.sh` | 离线计算、条件过滤、图层裁剪、交互和报告 / Offline logic, filters, clipping, interaction and report |
| `./test.sh --probe` | 强制实验检测，六轮中最后两轮须完整通过 / Force discovery and require complete CPU, GPU and applicable battery coverage in both final samples |
| `./test.sh --live` | 真机读取、应用内鼠标事件、模拟休眠通知、退出 / Real readings, synthetic events, simulated sleep notifications and quit |
| `./test.sh --dialog` | 打开并取消保存窗口 / Open and cancel the save dialog |
| `./compatibility.sh` | 按部署目标编译，测试在本机运行，跳过项单列 / Build by target, run tests on the host and list skips |

## 提交适配信息 / Reporting compatibility

右键选择「导出兼容性报告…」。导出完全自愿。检查 JSON 后，可附上测试步骤、实测结果和缺失项目。请勿附带设备序列号、完整系统报告或其他个人信息。

Reports include only schema, app and OS versions, model identifier, chip, support level, state, candidate key names and grouped eligible keys. A recognized key may lack a current reading. The app never uploads the file. Please review it before sharing and describe the test steps and any missing readings.
