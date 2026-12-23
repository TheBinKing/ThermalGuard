# Security

English · [简体中文](docs/zh-CN/security.md)

## Permission model

| Part | Runs as | Responsibilities |
|---|---|---|
| App, `ThermalGuard.app` | Regular user | Read temperatures and fan speed, draw the interface, record history, throttle the user's own apps |
| Fan control component, `local.thermalguard.daemon` | Administrator (root) | Set fan speed, switch Low Power Mode |

Reading temperatures needs no special rights, but changing fan speed does. The privileged part is therefore a separate component that is kept as small as possible.

The component accepts only three requests: read status, change the fan mode or curve, and switch Low Power Mode. Requests arrive through a local socket, `/var/run/thermalguard.sock`. The component checks the caller's user ID and accepts only root and the user who installed it. Every curve is validated first; an invalid one is rejected and the current settings stay in place.

The administrator password is collected by the macOS authorization prompt during installation. ThermalGuard never sees or stores it.

## Data

- No network access, analytics, accounts or ads.
- Temperature history and the overheating log are stored only on this Mac, in `~/Library/Application Support/ThermalGuard`. The log includes the locations of the busiest apps at the time. For apps inside your home folder, the location contains your account name.
- The component keeps its settings and log in `/Library/Application Support/ThermalGuard`.

Before attaching a log or screenshot to an issue, check it for anything you would rather keep private, such as which apps you have installed.

## Current limits

- **No Apple Developer ID signature or notarization.** The app does not check whether the component has been modified before installing it. Malware already on the Mac could replace the file during a reinstall and gain administrator rights. Get installers only from a source you trust, and verify their checksums.
- The component checks which user is calling, not which program. Any program running as that user can change the fan mode or switch Low Power Mode, but nothing else.

Planned improvements are listed in [Known issues](docs/known-issues.md).

## Verify a download

Every release includes `SHA256SUMS.txt`. Put it in the same folder as the installer and run:

```bash
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
```

## Report a vulnerability

Please contact the repository owner directly instead of opening an issue.
