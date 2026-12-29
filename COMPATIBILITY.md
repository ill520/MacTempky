# 兼容性与复测 / Compatibility and testing

## 支持级别 / Support levels

| 范围 / Scope | 状态 / Status |
|---|---|
| Mac15,12 · Apple M3 · macOS 27.0.1 | 真机通过 / Tested on hardware |
| 其他 M1–M5 Mac / Other M1–M5 Macs | 实验性 / Experimental |
| Intel Core / Xeon | 实验性，未实测 / Experimental, unverified |
| 未识别机型 / Unidentified Mac | 暂不支持 / Unsupported |
| macOS 14.0、15.0、26.0、27.0 | arm64 构建目标 / Build targets |
| macOS 14.0、15.0、26.0 | x86_64 构建目标 / Build targets |
| macOS 13 及以前 / Earlier releases | 低于最低部署版本 / Below the deployment target |

编译和测试使用 Apple Swift 6.4、macOS SDK 26.5 和 27.0。所有测试程序均在 macOS 27.0.1 执行。每个旧版本、每款机型都需要单独验证，尤其是休眠恢复、外接屏和温度键分组。

All test binaries ran on macOS 27.0.1. Changing the deployment target does not emulate another OS. Test older OS releases on actual hardware, especially sleep, external displays and sensor grouping.

## 规则 / Rules

Mac15,12 使用按键名验证的固定范围。其他受支持芯片仅枚举可识别的温度候选键，最多检查 8192 个索引、1024 个温度候选。实测机型仅采用 4 字节浮点数据。实验路径还可识别 2 字节 sp78 有符号定点数。Apple 芯片以 Tp、Te 与 Tg 作为候选组。Intel 仅试探 TC0D、TC0P、TCXC、TC 加单个数字再加 C 以及 TG0D、TG0P、TG1D、TG1P，不保证机型存在对应键或分类准确。实验检测要求至少连续三轮读数在 5–160°C 内、相对首次值变化至少 0.05°C，且同组另一条符合条件的读数与其相差不超过 25°C。通过后保留独立热点，不再对极值做组间平均。缺测或越界需重新校验。

所有机型的非电池测点只接收 5–160°C。电池只检查 TB0T、TB1T、TB2T，要求 1–85°C，优先与系统电池温度相差不超过 3°C。没有有效参考值时，要求同一对电池键连续三轮相差不超过 3°C。其他未确认的部件不计入实验模式。规则用于降低误判，不能证明芯片内部传感器的位置与校准精度。

完整校验要求同时取得 CPU、GPU 和应有的电池读数。无电池的台式机无需电池读数。右键诊断区分部分可用、测点校验超时和读取超时。采样子进程的响应上限为 64 KiB。超时后不会复用旧值，若两个旧进程均未能退出则暂停创建新进程，等待资源释放。

For experimental profiles, four-byte floats and two-byte sp78 values are considered. Intel CPU and GPU key assignments are unverified hypotheses. CPU and GPU candidates must vary and agree with a peer after at least three consecutive valid samples. Battery keys must match a system reference or agree with one another over three samples. Unclassified readings are omitted. These checks are heuristics, not independent calibration. No experimental profile automatically becomes verified.

## 测试命令 / Checks

| 命令 / Command | 覆盖 / Coverage |
|---|---|
| `./build.sh --universal` | 通用构建，仅本地签名 / Universal build, local signature only |
| `./build.sh` | 本地构建和签名 / Local build and ad hoc signature |
| `./test.sh` | 离线计算、条件过滤、图层裁剪、交互和报告 / Offline logic, filters, clipping, interaction and report |
| `./test.sh --probe` | 强制实验检测，六轮中最后两轮须完整通过 / Force discovery and require complete CPU, GPU and applicable battery coverage in both final samples |
| `./test.sh --live` | 真机读取、应用内鼠标事件、模拟休眠通知、退出 / Real readings, synthetic events, simulated sleep notifications and quit |
| `./test.sh --dialog` | 打开并取消保存窗口 / Open and cancel the save dialog |
| `./compatibility.sh` | 按部署目标编译，测试在本机运行，跳过项单列 / Build by target, run tests on the host and list skips |

## 换机验收 / Hardware verification

1. 在目标 Mac 上从干净目录构建，运行 `./test.sh --live` 和 `./test.sh --probe`。记录系统版本、机型、是否缺测。实验检测通过不能证明传感器位置准确。
2. 连接第二块屏幕，分别调整左右顺序和缩放，拖到四边。拖动途中拔下外接屏，检查悬浮条回到可见区域。重连时应恢复上次保存的停靠位置。
3. 正常休眠后唤醒，检查旧读数已清空、采样已恢复。将鼠标移到曲线缺测段，确认估算读数带有 ≈ 且未计入实测峰谷。合盖外接屏模式可能不会使机器休眠。模拟通知只覆盖程序逻辑。

Test on the target Mac with external display changes and actual sleep and wake. Synthetic events do not prove hardware compatibility.

## 维护者分发 / Distribution

`./distribution.sh` 默认仅在本机预检工具和 Developer ID Application 身份。缺证书会退出，返回 2。发布前先在本机测试通用包。只有获得授权并准备好钥匙串中的签名身份和公证配置后，才可设置环境变量 `DEVELOPER_ID_SHA1`（证书指纹）和 `NOTARY_PROFILE`（配置名）并执行 `./distribution.sh --submit-to-apple`。此操作会把新构建的应用发送给 Apple，不要在源码中填写密码。

The default preflight is local. Only the explicit submission option sends a freshly built universal app to Apple. After acceptance, it staples and verifies the ticket and checks system policy before creating a ZIP. It does not publish a release. Check the final download on a separate Mac. See [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## 提交适配信息 / Reporting compatibility

右键选择「导出兼容性报告…」。导出完全自愿。检查 JSON 后，可附上测试步骤、实测结果和缺失项目。请勿附带设备序列号、完整系统报告或其他个人信息。

Reports include only schema, app and OS versions, model identifier, chip, support level, state, candidate key names and grouped eligible keys. A recognized key may lack a current reading. The app never uploads the file. Please review it before sharing and describe the test steps and any missing readings.
