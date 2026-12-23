<p align="center"><img src="docs/images/icon.png" width="112" alt="散热管家图标"></p>
<h1 align="center">散热管家 ThermalGuard</h1>
<p align="center">Mac 菜单栏上的散热小程序：看温度，按温度调风扇，找出发热的程序并给它降速。<br>不联网，不收集数据。</p>
<p align="center">macOS 14 及以上 · Apple 芯片 · 带风扇的 Mac · 当前版本 3.2.1</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/overview.png">
  <img src="docs/images/overview-dark.png" alt="总览页：温度刻度盘、机身透视图、各部位读数、温度走势和发热排行">
</picture>

> 截图里的程序列表、历史和读数都是演示数据。

## 为什么做它

突然跑重活时，芯片几秒内就能冲过 100°C，而系统自带的风扇策略往往慢半拍才加速。散热管家让风扇按你定的曲线提前转起来，同时告诉你是谁在发热，并能单独给那个程序降速。

## 主要功能

| 页面 | 能做什么 |
|---|---|
| **总览** | 温度刻度盘、机身透视图（风扇按真实转速快慢转）、各部位读数、温度和风扇走势、发热排行、建议 |
| **发热程序** | 整机功耗花在哪；按程序合并进程，看 CPU 占用、耗电、累计用时；可设“过热时降速”或“一直降速” |
| **历史** | 7 天温度、每小时最高温度、每次过热的经过（多热、多久、风扇怎么反应、当时谁在跑） |
| **风扇曲线** | 安静、均衡、强冷三套预设，也可以直接拖圆点自定义 |
| **设置** | 主题、菜单栏显示内容、过热线、通知、低功耗、风扇控制组件、清空历史 |

<table>
<tr><td width="50%"><img src="docs/images/curve-dark.png" alt="风扇曲线页"></td><td width="50%"><img src="docs/images/apps-dark.png" alt="发热程序页"></td></tr>
<tr><td><img src="docs/images/history-dark.png" alt="历史页"></td><td align="center"><img src="docs/images/panel-dark.png" width="230" alt="菜单栏弹窗"></td></tr>
</table>

## 安装

### 用安装包

1. 在 [Releases](../../releases) 下载最新的 `ThermalGuard-3.2.1.dmg`，打开后把 ThermalGuard 拖进“应用程序”。
2. 第一次打开会被 macOS 拦住，因为程序还没有苹果的开发者签名。到“系统设置 → 隐私与安全性”，在页面下方点“仍要打开”。
3. 如果装了 iFan、Macs Fan Control、TG Pro 之类的风扇程序，先退出，否则两边会抢风扇。
4. 在主窗口点“安装…”，在系统弹出的窗口里输入管理员密码。装好后直接启用“均衡”曲线。

不做第 4 步也能看温度、记历史、给程序降速，只是不能调风扇和切换低功耗模式。

### 从源码编译

只需要苹果的命令行工具（`xcode-select --install`），不需要完整的 Xcode。

```bash
./install.sh
```

它会编译、放进“应用程序”并打开。

## 使用

- 左侧栏切换页面，或按 ⌘1–⌘4，设置是 ⌘,。右上角随时切换风扇模式。
- 点菜单栏图标是精简弹窗。关掉主窗口后，程序继续在菜单栏运行。
- 想开机就有温度显示，在“设置”里打开“登录时启动”。

### 三种风扇模式

| 模式 | 效果 |
|---|---|
| 系统自动 | 完全交给 macOS |
| 温控曲线 | **安静** 70°C 起加速，95°C 全速；**均衡** 60°C 起，92°C 全速；**强冷** 50°C 就有 20%，85°C 全速 |
| 全速 | 一直最高转速 |

- 升温时约 4 秒内就能从最低加到全速，降温时慢慢减速，避免忽快忽慢。
- 曲线从 0% 起步时，凉下来一分钟后交还系统，风扇可以完全停转，热起来再自动接管。
- 持续重负载时，风扇全速也可能压不到 90°C 以下。这时打开低功耗模式，或给最耗电的程序降速，效果更直接。

### 命令行

```bash
/Library/PrivilegedHelperTools/local.thermalguard.daemon status
```

```bash
/Library/PrivilegedHelperTools/local.thermalguard.daemon set curve balanced
```

模式可以是 `auto`、`curve`、`full`；预设可以是 `quiet`、`balanced`、`cool`。

## 它会不会把电脑弄坏

风扇控制按“出了任何问题都交还系统”来设计：

- 平滑后的温度到 97°C，曲线模式强制全速，降到 88°C 以下才解除。
- 转速不会低于硬件标明的最低值，也不会超过最高值。
- 读不到温度、写风扇失败、正常停止、电脑睡眠时，都把风扇交还系统。
- 控制组件被强行结束后会自动重启，并先交还风扇，再重新接管。

权限方面，只有调风扇的小组件有管理员权限，界面程序没有。组件只接受安装者本人的三种请求。细节和目前的不足见 [SECURITY.md](SECURITY.md)。

## 占用

在 MacBook Pro 16 寸（M4 Pro）上实测，百分比以一个 CPU 核心为 100%：

| 状态 | 程序 CPU | 内存 |
|---|---|---|
| 只在菜单栏 | 约 0.1% | 约 11 MB |
| 总览页开着、在最前面 | 约 3% | 平均约 160 MB，大部分是系统的画图缓存 |

风扇控制组件另占约 0.3% CPU。

## 卸载

先在“设置”里点“卸载…”，再退出程序，把它移到废纸篓。**顺序不能反**：直接删程序的话，风扇控制组件会留在后台继续工作。

想把历史记录也删掉，再删除 `~/Library/Application Support/ThermalGuard`。

## 适用范围

只在 MacBook Pro 16 寸 M4 Pro、macOS 15.1 上完整验证过。别的机型传感器和风扇的编号可能不同，使用前请先看 [已知问题](docs/known-issues.md)。不支持 Intel Mac。

## 更多文档

- [更新日志](CHANGELOG.md)
- [工作原理](docs/architecture.md)
- [安全说明](SECURITY.md)
- [已知问题](docs/known-issues.md)
- [开发指南](CONTRIBUTING.md)

## 致谢与授权

风扇接管时“先请系统让出”的做法参考了开源项目 [Stats](https://github.com/exelban/stats)，没有使用它的代码。

本项目目前没有选择开源许可证，保留所有权利。
