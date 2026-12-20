# MacTempky

MacTempky 是一款贴在 Mac 屏幕边缘的温度悬浮条。平时看颜色，鼠标移上去就能看到 CPU、GPU、电池读数和近 24 小时的温度曲线。

[**下载 1.2.0 测试版源码**](https://github.com/ill520/MacTempky/releases/download/v1.2.0-beta.1/MacTempky-1.2.0-beta.1-source.zip)　·　[安装步骤](#安装)　·　[兼容性](#兼容性)　·　[反馈机型](https://github.com/ill520/MacTempky/issues/new?template=compatibility.yml)　·　[English](README.en.md)

![MacTempky 展开后的温度面板，右侧为贴边温度条，底部曲线标出最高温和最低温](docs/images/cover.png)

<sub>macOS 14+　｜　Swift · AppKit　｜　无第三方依赖　｜　[MIT 许可](LICENSE)　｜　配图使用模拟读数</sub>

## 安装

> 这是**源码测试版**，需要在 Mac 上编译一次。当前没有经过 Apple 公证的成品安装包。首次使用建议先看[机型支持范围](#兼容性)。

1. **准备工具。** 如果已经安装 Xcode 或 Apple 命令行工具，可跳过这步。否则按 ⌘ 空格，搜索并打开「终端」，输入 `xcode-select --install`，按系统提示完成[安装](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/)。
2. **下载并解压。** 在[发布页](https://github.com/ill520/MacTempky/releases/tag/v1.2.0-beta.1)下载 `MacTempky-1.2.0-beta.1-source.zip`，双击解压。若旧版正在运行，请先从旧版面板退出。
3. **启动。** 打开解压后的文件夹，双击 **启动.command**。看到「已生成」后，找屏幕**右边缘中间**的圆角细条。应用没有主窗口和程序坞图标。

<details>
<summary>想从终端构建，或找不到生成的应用？</summary>

在终端输入 `cd` 和一个空格，把解压后的文件夹拖进终端，按回车。确认当前目录里有 `build.sh`，然后运行下面的命令。它会在本机编译，成功后打开应用。

```sh
./build.sh && open -g .build/release/MacTempky.app
```

要在访达里定位应用，运行 `open -R .build/release/MacTempky.app`。可以先退出应用，再将它拖到「应用程序」文件夹。以后直接双击打开，无需每周重新下载。若系统提示缺少开发工具，请先完成第 1 步。

</details>

## 使用

| 想做什么 | 操作 |
| --- | --- |
| 快速查看 | 鼠标移到细条上，移开后面板收起 |
| 一直显示 | 单击细条固定面板，再点一次收起 |
| 换到另一边 | 按住细条拖到屏幕上、下、左、右边缘，松手吸附。下次启动保留位置 |
| 避开窗口 | 拖动已展开的面板，沿当前边移动。连接多屏时也可以右键选择屏幕 |
| 查看峰谷时间 | 将鼠标停在温度曲线上 |
| 查看检测状态或退出 | 右键细条。也可以点面板右上角的「退出」 |

<p align="center"><img src="docs/images/edges.png" width="680" alt="温度条在左、右、上、下四边的停靠示意，颜色随温度变化"></p>

温度条按系统可用区域避让菜单栏和程序坞。自动隐藏的程序坞弹出时可能暂时遮住细条。超过 80°C 时会出现电弧效果，颜色和动画只作视觉提示。

### 怎么看温度

- **当前温度**取本轮有效测点的最高值，约每秒刷新一次。面板注明来源。如果最高值来自其他测点，可能高于四张卡片中的数字。
- **灰叉或「不可用」**表示缺少有效读数。实验机型需连续多轮校验，部分测点可能始终无法识别。没有电池的桌面 Mac 不显示电池温度。
- **近 24 小时**记录每轮的最高值。曲线和侧边条使用同一套颜色，纵轴固定为 −10°C 至 130°C，60°C 居中。超过上限的点贴顶显示，峰值标签保留实测值。新安装时从最近 1 分钟开始，数据积累后逐渐扩展。休眠、退出和缺测会留下断点。

### 数据留在哪里

应用只读本机传感器，无需管理员权限，不联网。仅在本机保留最近 24 小时的时间、主条温度和断点，约每 30 秒以及正常退出和休眠时保存，重启后接续。过期数据从图中消失，在保存或启动时从数据库删除。强制退出可能丢失最后一批读数。

如果看到「未存盘」，请检查磁盘剩余空间和写入权限。右键导出的兼容性报告不包含温度历史，也不会自动上传。

## 兼容性

| 环境 | 当前状态 |
| --- | --- |
| 13 英寸 MacBook Air（M3，2024，Mac15,12）· macOS 27.0.1 | 真机通过 |
| 其他 M1–M5 系列、部分 Intel Core / Xeon Mac | 实验性检测，测点和部件归类仍需真机验证 |
| macOS 14、15、26、27 | Apple 芯片四个部署目标均构建通过，Intel 目标为 14、15、26。旧系统尚未实机验证 |
| macOS 13 及更早版本、未识别机型 | 暂不支持 |

**欢迎[反馈你的机型](https://github.com/ill520/MacTempky/issues/new?template=compatibility.yml)**，正常使用和遇到问题都可以反馈。请写明 Mac 型号、芯片、系统版本和哪些读数能显示。请勿公开序列号、个人路径、温度数据库或完整系统报告。

## 开发与核验

使用 Swift 和系统框架独立编写。默认脚本构建本机架构，`./build.sh --universal` 构建双架构应用。两者都使用本地临时签名。构建和测试环境、测点校验规则与分发检查见[兼容性说明](COMPATIBILITY.md)。

```sh
./test.sh          # 离线测试
./test.sh --live   # 真机采样、面板交互及模拟休眠
./test.sh --probe  # 检查实验性测点识别
./compatibility.sh # 按架构和部署目标构建
```

<details>
<summary>传感器、动画与存储细节</summary>

- Mac15,12（Apple M3）采用实测规则。其他 M1–M5 Mac 自动进入实验检测，未通过校验的通道不显示。Intel Core 和 Xeon 使用独立的实验候选键。应用通过独立子进程每秒只读查询 AppleSMC，因此活动监视器可能同时显示两个 MacTempky 进程。采样结果只经本地管道传递。无需管理员权限，无网络访问或硬件写入。
- Mac15,12 的规则共选取 141 个候选通道。CPU 均温与最高值使用 68 个 Tp、Te 通道，GPU 均温使用 12 个 Tg 通道。电池显示 TB0T、TB1T、TB2T 中的有效最高值。另有 58 个温度通道仅参与全机最高温，若其中之一最高则显示其原键名。不同键可能来自同一个物理测点，均温按有效通道计算。
- 系统没有公开这些键的完整校准表。分类基于本机观测，无法证明全部硬件均有覆盖。SMC 数据布局可能随系统更新变化。其他机型不套用此映射。应用每秒发起一次读取，硬件更新频率及单个通道的时间戳未知。
- 仅接收 5–160°C 的部件读数和 1–85°C 且通过交叉校验的电池读数。这些区间用于过滤数据。缺少部分测点会在面板标注，CPU 和 GPU 都缺测时主条显示灰叉，单独有效的电池读数仍可在详情中查看。
- 读取一批测点耗时达到 1 秒时丢弃该批次。连续 3 轮没有返回值或 12 轮未获得有效 CPU 或 GPU 读数，应用提示原因并等待 10 秒重新检测。采样进程约 2 秒未回复时清空旧温度并尝试重启采样，连续失败会延长重试间隔。长时间没有读数时，请从右键菜单查看状态并核对机型。
- 竖放从下向上填充，横放从左向右填充。填充比例为本轮有效最高值除以 130°C，限制在 0–100%。面板按真实读数显示一位小数。微小变化小于 0.12°C 时可省略视觉更新，跨越 80°C 仍立即响应。通常用 0.42 秒升温、0.96 秒降温，系统按屏幕刷新能力合成。超过 80°C 才有框内电弧和内发光。配色和特效仅作视觉提示，不代表系统热告警。

密集历史样本分段取平均，保留原始峰谷。系统仅保存主条历史，不保存各部件逐秒明细。

使用 Apple 的 [IOServiceOpen](https://developer.apple.com/documentation/iokit/1514515-ioserviceopen) 连接设备，依据 [Core Animation 图层说明](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CoreAnimation_guide/CoreAnimationBasics/CoreAnimationBasics.html) 从当前显示位置过渡，通过 [NSWorkspace 通知](https://developer.apple.com/documentation/AppKit/NSWorkspace/willSleepNotification) 暂停和恢复采样。AppleSMC 的键名与协议没有上述文档的兼容保证。

</details>
