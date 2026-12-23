# 开发指南

[English](../../CONTRIBUTING.md) · 简体中文

## 准备

需要 Apple 芯片的 Mac、macOS 14 以上和命令行工具（`xcode-select --install`）。没有 Xcode 工程，直接用 `swiftc` 编译。

## 语言

文档、代码注释、提交说明和版本发布以英文为主。中文版放在 `README.zh-CN.md` 和 `docs/zh-CN/`，改文档时两边一起改。

界面有简体中文和英文两种。界面上的文字写成 `L("中文", "English")`，两种放在一起；日期用 `Date.text(_:)`。语言设置、预设名称和组件提示的英文都在 `Sources/App/Lang.swift`。存进文件的内容不能随语言变化。

## 常用命令

| 命令 | 作用 |
|---|---|
| `./build.sh` | 编译界面、组件和测试，产物在 `build/` |
| `build/tmp/tests` | 测控制逻辑、历史存储和翻译 |
| `Tests/e2e.sh` | 用演练模式测组件，约 25 秒。不写硬件，但要在真 Mac 上跑，因为会读温控芯片 |
| `./install.sh` | 需要时先编译，再装进“应用程序”并打开 |
| `Tools/package.sh` | 编译并打成 `dist/ThermalGuard-<版本>.dmg` |

程序自带两个开发用的选项（可执行文件在 `build/ThermalGuard.app/Contents/MacOS/`）：

- `ThermalGuard --snapshot <目录> [--lang zh|en] [--dark] [--small]` 把每一页存成图片，全部用演示数据。加 `--switch` 会先用另一种语言打开，再点设置里的按钮切换；加 `--drag` 自检曲线拖动。
- `ThermalGuard --bench <none|overview|apps|history|curve|settings>` 量某一页的 CPU 和内存，约 40 秒。

组件的演练模式不碰硬件，可以放心试：

```bash
mkdir -p /tmp/tg-state && build/tmp/thermalguardd --dry-run --socket /tmp/tg.sock --state /tmp/tg-state
```

## 改动时注意

- 改了 `Sources/Daemon` 或 `Sources/Shared`，要在程序里重新安装一次组件才会生效。界面需要组件的新功能时，把 `DaemonStatus.current` 加一，旧组件会提示更新。
- 改了界面文字，两种语言都要渲染一遍，再加上 `--small`，看有没有被截断的字。英文通常更长。
- 改了界面要用 `--bench` 量一次：每页应在 2% 左右，不开窗口约 0.1%。滚动数字、大面积阴影和一直转的动画最费电。
- 任何会动硬件的代码，先想清楚中途失败怎么交还系统，并在 `Tests/e2e.sh` 里加一条故障演练。
- 截图和测试数据不要用自己电脑上的真实程序列表。

## 发布新版本

1. 改 `Resources/Info.plist` 和中英文 README 里的版本号，在中英文更新日志里写清楚变化，以及要不要重装组件。
2. 跑完两套测试。
3. 运行 `Tools/package.sh`，把 `dist/` 里的安装包和校验值传到 Releases。
