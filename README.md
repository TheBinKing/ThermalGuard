# 散热管家（ThermalGuard）

Mac 菜单栏上的本地散热小程序：看温度、按温度调风扇、找出发热的程序并降速。不联网，不收集数据。

## 安装

1. 运行 `./install.sh`，菜单栏会出现温度图标。
2. 退出 iFan（两个程序同时控制风扇会互相抢）。
3. 点图标，再点“安装风扇控制组件”，在系统弹出的窗口里输入管理员密码。
4. 选“温控曲线”，从“均衡”开始用。

不做第 3 步也能看温度、给程序降速，只是不能调风扇。

## 三种风扇模式

| 模式 | 效果 |
|---|---|
| 系统自动 | 完全交给 macOS |
| 温控曲线 | 安静：70°C 起加速，95°C 全速；均衡：60°C 起，92°C 全速；强冷：50°C 就有 20%，85°C 全速 |
| 全速 | 一直最高转速 |

曲线数值在 `Sources/Shared/Model.swift` 的 `Preset` 里，改完重新运行 `./build.sh`、`./install.sh`，再在程序里重装一次控制组件。

## 安全设计

- 热点温度平滑后达到 97°C，曲线模式强制全速，降到 88°C 以下才解除。
- 连续三次读不到温度、写风扇失败、正常停止、电脑睡眠时，都把风扇交还系统。
- 控制组件被强杀后会自动重启，并先交还风扇，再按原来的模式接管。
- 转速不会低于硬件标明的最低值，也不会超过最高值。
- 控制组件以管理员身份运行，但只接受安装者本人的“查状态”和“换模式/曲线”两种请求。
- 退出菜单栏程序后，已选的风扇模式仍在后台生效。要彻底停用，选“系统自动”或点“卸载组件”。

## 命令行

```bash
/Library/PrivilegedHelperTools/local.thermalguard.daemon status
/Library/PrivilegedHelperTools/local.thermalguard.daemon set auto
```

日志：`/Library/Application Support/ThermalGuard/daemon.log`

## 卸载

先在程序里点“卸载组件”，再退出程序，把 `/Applications/ThermalGuard.app` 移到废纸篓。

## 开发

- `./build.sh` 编译；`build/tmp/tests` 测控制逻辑；`Tests/e2e.sh` 用演练模式测控制组件，不写硬件。
- 在 MacBook Pro 16 寸 M4 Pro（Mac16,7）、macOS 15.1 上开发，换别的机型要重新验证传感器和风扇键名。
