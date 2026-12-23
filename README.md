<p align="center"><img src="docs/images/icon.png" width="112" alt="ThermalGuard icon"></p>
<h1 align="center">ThermalGuard</h1>
<p align="center"><b>Thermal management for Apple silicon Macs</b><br>See where the heat comes from, cool down before it builds up, and keep demanding apps in check.</p>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>
<p align="center">macOS 14 or later · Apple silicon · Macs with fans · Version 3.2.1</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/overview.png">
  <img src="docs/images/overview-dark.png" alt="Overview: temperature gauge, internals view, component readings, trends and top heat sources">
</picture>

> Screenshots use demo data. The app interface is currently in Simplified Chinese; see the [interface guide](#interface-guide) for English names.

## Overview

macOS keeps your Mac within safe limits, but it often waits until the chip is already hot before speeding up the fans, and it gives little indication of which app is causing the heat.

ThermalGuard covers the full cycle in one native app: **monitor** the whole machine, **control** the fans, **manage** the apps that generate the heat, and **review** what happened over the past week.

| When you want to… | ThermalGuard lets you… |
|---|---|
| Run long builds, exports or simulations | Spin the fans up early with a curve that follows chip temperature |
| Work in a quiet room | Keep the fans at their slowest, or fully stopped, until the chip warms up |
| Find out why the Mac is hot | See the apps behind the load, with their CPU use, power draw and total CPU time |
| Stop a background app from heating things up | Throttle that app only, always or just while the Mac is overheating |
| Look into a slowdown that already happened | Open the overheating log: how hot, how long, what was running, how the fans responded |

## Features

### Monitor: the whole machine at a glance

- **Live readings** for the hottest points on the CPU and GPU, SSD, battery, total system power and fan speed.
- **Internals view** that shows heat and airflow where they happen. The chip glows with temperature and the fans turn in step with their real speed.
- **Trends** for temperature and fan speed over 10 minutes, 1 hour, 24 hours or 7 days.
- **Menu bar companion** with your choice of readout, plus a compact panel for checking status and switching fan modes without opening the main window.

<p align="center"><img src="docs/images/panel-dark.png" width="240" alt="Menu bar panel with chip temperature, fan speed, power, fan modes and top heat sources"></p>

### Control: cooling that follows temperature

<img src="docs/images/curve-dark.png" alt="Fan curve editor with presets, live temperature and time spent at each temperature">

- **Three modes**: leave the fans to macOS, follow a temperature curve, or run at full speed.
- **Three presets** (Quiet, Balanced, Max Cooling) and a **custom curve** you shape by dragging points or entering exact values.
- **Tuning based on your own usage**: the editor shows the current temperature and how long the chip spent at each temperature over the last 24 hours, so you can adjust the range that matters.
- **Smooth response**: fast to ramp up, gradual to slow down, without constant changes in fan noise.
- **Always on**: your fan mode keeps working after you quit the app.

### Manage: heat and power by app

<img src="docs/images/apps-dark.png" alt="Per-app CPU load, power, accumulated CPU time and throttling policy">

- **App-level view**: helper processes are grouped under the app they belong to and can be ranked by CPU load, power or accumulated CPU time.
- **Power breakdown**: see how much goes to your top apps and how much to the display, system and other components.
- **Per-app policy**: *No limit*, *Throttle when hot* or *Always throttle*. Throttled apps run mainly on the efficiency cores. They slow down but stay open, and return to normal when the limit is lifted.
- **Low Power Mode** can be switched from the same app when the whole Mac needs to run cooler.

### Review: history, alerts and advice

<img src="docs/images/history-dark.png" alt="24-hour trend, hourly heat map for 7 days and overheating log">

- **7-day heat map** of the highest temperature in every hour, which makes recurring hot periods easy to spot.
- **Overheating log** with peak temperature, duration, the busiest apps, fan response and peak power for each event.
- **Your own threshold**: choose 85, 90, 95 or 100°C, with an optional notification when it is reached.
- **Advice you can act on**: ThermalGuard points out long-running heat sources, conflicts with other fan utilities and slow system response, with a one-click fix where one is available.

### Designed for daily use

- **Fails safe**: if anything goes wrong with fan control, the fans go back to macOS. See [Safety](#safety).
- **Private**: no network access, accounts, analytics or ads. Your data stays on your Mac.
- **Lightweight**: about 0.1% CPU while it sits in the menu bar. See [Resource use](#resource-use).
- **Native**: built with Swift and SwiftUI, with light and dark themes.

## Compatibility

| Mac | Status |
|---|---|
| MacBook Pro 16-inch, M4 Pro, macOS 15.1 | Fully tested |
| Other M1, M2 and M4 Macs with fans | Expected to work, not tested |
| M3 family | Not tested. Sensor names may differ and readings may be incomplete. **Do not install fan control** |
| MacBook Air and other fanless Macs | Monitoring only. **Do not install fan control** |
| Intel Macs | Not supported |

See [Known issues](docs/known-issues.md) for details.

## Getting started

### Install

1. Download `ThermalGuard-3.2.1.dmg` from [Releases](../../releases), open it and drag ThermalGuard to Applications.
2. macOS blocks the first launch because the app is not yet signed with an Apple Developer ID. Go to **System Settings → Privacy & Security** and click **Open Anyway**.
3. Quit other fan utilities such as iFan, Macs Fan Control or TG Pro. Two apps cannot share the fans.
4. To enable fan control, click **安装…** (Install) in the main window and enter an administrator password in the macOS prompt. The curve selected in the app, Balanced by default, starts right away.

Step 4 is optional. Monitoring, history, alerts and per-app throttling work without it; fan control and the Low Power Mode switch need it.

### Build from source

You only need Apple's Command Line Tools (`xcode-select --install`), not the full Xcode.

```bash
./install.sh
```

This builds the app, copies it to Applications and opens it.

## Fan modes

| Mode | Behavior | Best for |
|---|---|---|
| **System** | macOS controls the fans | Everyday light use |
| **Curve: Quiet** | Ramps up from 70°C, full speed at 95°C | Meetings, reading, quiet rooms |
| **Curve: Balanced** | Ramps up from 60°C, full speed at 92°C | Daily work (recommended) |
| **Curve: Max Cooling** | Starts at 20%, ramps up from 50°C, full speed at 85°C | Long, heavy workloads |
| **Curve: Custom** | Your own points, reaching full speed by 95°C at the latest | Fine-tuning |
| **Full speed** | Maximum speed at all times | Short bursts of extreme load |

With a curve that starts at 0%, the fans go back to macOS after a minute of cool running so they can stop completely. ThermalGuard takes over again when the chip warms up.

Under sustained heavy load, the chip may stay above 90°C even at full fan speed. Low Power Mode, or throttling the most demanding app, then helps more than airflow.

### Command line

Fan modes can also be scripted:

```bash
/Library/PrivilegedHelperTools/local.thermalguard.daemon status
```

```bash
/Library/PrivilegedHelperTools/local.thermalguard.daemon set curve balanced
```

Modes are `auto`, `curve` and `full`. Presets are `quiet`, `balanced` and `cool`.

## Interface guide

| In the app | English | What it covers |
|---|---|---|
| 总览 | Overview | Live temperature, internals view, trends, top heat sources, advice |
| 发热程序 | Apps | CPU load, power and throttling policy for each app |
| 历史 | History | 7-day trends, hourly heat map, overheating log |
| 风扇曲线 | Fan curve | Presets and custom curve |
| 设置 | Settings | Theme, menu bar readout, launch at login, alerts, Low Power Mode, fan control component |
| 系统自动 / 温控曲线 / 全速 | System / Curve / Full speed | Fan modes |
| 安静 / 均衡 / 强冷 / 自定义 | Quiet / Balanced / Max Cooling / Custom | Fan curves |
| 不限制 / 过热时降速 / 一直降速 | No limit / Throttle when hot / Always throttle | App policies |

Shortcuts: ⌘1–⌘4 switch pages and ⌘, opens Settings.

## Safety

Fan control follows one rule: when in doubt, give the fans back to macOS.

- **Overheat protection**: at 97°C, curve mode switches to full speed until the chip is below 88°C.
- **Hardware limits**: fan speed always stays within the minimum and maximum reported by the Mac.
- **Automatic handover**: control returns to macOS if temperatures cannot be read, a fan command fails, the Mac goes to sleep or the component stops.
- **Crash recovery**: if the component is killed, it restarts, releases the fans first and then resumes your settings.
- **Least privilege**: only a small background component runs with administrator rights. The app itself does not.

[SECURITY.md](SECURITY.md) describes the permission model and its current limits.

## Resource use

Measured on a 16-inch MacBook Pro with M4 Pro, where 100% is one CPU core:

| State | App CPU | Memory |
|---|---|---|
| Menu bar only | About 0.1% | About 11 MB |
| Overview open and in front | About 3% | About 160 MB on average, mostly system graphics cache |

The fan control component uses another 0.3% or so.

## Uninstall

1. Open **设置** (Settings) and click **卸载…** (Uninstall) to remove the fan control component.
2. Quit ThermalGuard and move it to the Trash.

**Keep this order.** If you delete the app first, the component keeps running in the background.

To remove your history as well, delete `~/Library/Application Support/ThermalGuard`.

## Documentation

- [Changelog](CHANGELOG.md)
- [Architecture](docs/architecture.md)
- [Security](SECURITY.md)
- [Known issues](docs/known-issues.md)
- [Contributing](CONTRIBUTING.md)
- [中文文档](README.zh-CN.md#文档)

## Acknowledgements and license

The approach of asking macOS to yield before taking over the fans was informed by the open-source project [Stats](https://github.com/exelban/stats). None of its code is used.

No open-source license has been chosen yet. All rights reserved.
