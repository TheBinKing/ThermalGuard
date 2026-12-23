# Architecture

English · [简体中文](zh-CN/architecture.md)

## Overview

```mermaid
flowchart LR
  subgraph User["Regular user"]
    UI["App<br>menu bar, main window"]
    H[("Temperature history<br>Overheating log")]
  end
  subgraph Admin["Administrator"]
    D["Fan control component<br>updates every 2 seconds"]
    C[("Mode and curve<br>Log")]
  end
  SMC["SMC<br>temperature, fan speed, power"]
  P["Other apps"]
  UI -- "read temperature and fan speed" --> SMC
  D -- "read temperature, set fan speed" --> SMC
  UI <-- "local socket: status, mode, Low Power Mode" --> D
  UI -- "measure load, throttle" --> P
  UI --- H
  D --- C
```

The two parts are independent. The fans keep following the selected mode after the app quits, and the app can still show temperatures when the component is not installed.

## One fan control cycle

```mermaid
flowchart TD
  A["Read the hottest CPU and GPU points"] --> B{"Reading available?"}
  B -- "missing 3 times in a row" --> R["Release fans to macOS"]
  B -- yes --> S["Smooth: follow rises quickly, falls slowly"]
  S --> E{"Smoothed value at 97°C?"}
  E -- yes --> F["Force full speed until below 88°C"]
  E -- no --> Q{"Curve starts at 0% and chip has been cool for a minute?"}
  Q -- yes --> R
  Q -- no --> K["Look up the target on the curve and limit the rate of change"]
  F --> W["Set fan speed"]
  K --> W
  W --> V{"Write succeeded?"}
  V -- no --> R
```

The main parameters are in `Governor`, in `Sources/Shared/Model.swift`:

| Parameter | Value | Purpose |
|---|---|---|
| Rise / fall smoothing | 4 s / 25 s | Chip temperature can jump 20°C in a second or two. Following it directly would make the fans surge |
| Maximum rise / fall per second | 25% / 2.5% | Ramp up decisively, slow down gently |
| Force / release full speed | 97°C / 88°C | The gap prevents switching back and forth |
| Cool time before release | 60 s | Manual mode cannot go below 1350 RPM. The fans can stop only after macOS takes over |

## Taking over the fans

macOS manages the fans too, so there are two cases:

1. macOS is not holding the fans (`F0Md` is 0). Manual mode is written directly. The hardware responds with a slight delay, so the value is read back after a short wait.
2. macOS is holding the fans (`F0Md` is 3). Direct writes are rejected. The component first writes `Ftst` to ask macOS to yield, then retries every 2 seconds. On M4 Pro this usually takes 8 to 14 seconds, during which macOS stays in control. The component waits up to 40 seconds.

If this fails, control returns to macOS and the component tries again after a minute. A marker file is written before any hardware change. If the component is killed, it finds the marker on restart and releases the fans first.

## Throttling apps

ThermalGuard uses macOS background priority, with the same effect as `taskpolicy -b`. The app runs mainly on the efficiency cores, so it slows down but is never closed, and the change can be undone at any time. It works only on the user's own processes.

## Keeping resource use low

- Temperatures are sampled every 2 seconds while the interface is visible. When the window is closed, covered or minimized, sampling drops to every 5 seconds and drawing stops.
- Data for the user's own processes comes straight from the kernel. Processes owned by other users can be read only through `ps`, so they are checked every 12 seconds.
- Fan blades are drawn once as images and rotated by the system compositor, only while the window is in front.
- Statistics for the 7-day history process only new data.

## File locations

| Location | Contents |
|---|---|
| `/Applications/ThermalGuard.app` | The app, including the component and its installation script |
| `/Library/PrivilegedHelperTools/local.thermalguard.daemon` | Fan control component |
| `/Library/LaunchDaemons/local.thermalguard.daemon.plist` | Starts the component at boot |
| `/Library/Application Support/ThermalGuard/` | Component settings, log and marker file |
| `/var/run/thermalguard.sock` | Communication between the app and the component |
| `~/Library/Application Support/ThermalGuard/` | Temperature history and overheating log |

## Source layout

| Folder | Contents |
|---|---|
| `Sources/Shared` | SMC access, control logic, history storage and messaging, used by both parts |
| `Sources/Daemon` | Fan control component |
| `Sources/App` | App interface |
| `Tests` | `main.swift` tests control logic and history; `e2e.sh` tests the component in dry-run mode |
| `Tools` | Icon generation and packaging |
