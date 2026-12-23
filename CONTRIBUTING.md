# Contributing

English · [简体中文](docs/zh-CN/contributing.md)

## Requirements

An Apple silicon Mac with macOS 14 or later and the Command Line Tools (`xcode-select --install`). There is no Xcode project; everything is built directly with `swiftc`.

## Language

English is the primary language for documentation, code comments, commit messages and releases. Chinese versions live in `README.zh-CN.md` and `docs/zh-CN/`. When you change a document, update both.

The interface is available in English and Simplified Chinese. Write visible text as `L("中文", "English")`, with both versions side by side, and format dates with `Date.text(_:)`. `Sources/App/Lang.swift` holds the language setting, the preset names and the English versions of the component's messages. Values saved to disk must not depend on the language.

## Common commands

| Command | Purpose |
|---|---|
| `./build.sh` | Build the app, component and tests into `build/` |
| `build/tmp/tests` | Test control logic, history storage and translations |
| `Tests/e2e.sh` | Test the component in dry-run mode, about 25 seconds. It never writes to hardware but reads the sensors, so it needs a real Mac |
| `./install.sh` | Build if needed, copy to Applications and open |
| `Tools/package.sh` | Build and package as `dist/ThermalGuard-<version>.dmg` |

The app has two developer options. The executable is in `build/ThermalGuard.app/Contents/MacOS/`.

- `ThermalGuard --snapshot <folder> [--lang zh|en] [--dark] [--small]` renders every page to an image with demo data. Add `--switch` to start in the other language and change it with the picker in Settings, or `--drag` to test dragging on the curve editor.
- `ThermalGuard --bench <none|overview|apps|history|curve|settings>` measures CPU and memory for one page, about 40 seconds.

The component's dry-run mode never touches hardware, so it is safe to experiment with:

```bash
mkdir -p /tmp/tg-state && build/tmp/thermalguardd --dry-run --socket /tmp/tg.sock --state /tmp/tg-state
```

## Guidelines

- Changes to `Sources/Daemon` or `Sources/Shared` take effect only after the component is reinstalled from the app. If the app depends on a new component feature, increase `DaemonStatus.current` so that older components prompt for an update.
- After changing visible text, render both languages, also with `--small`, and look for cut-off labels. English is usually longer.
- Run `--bench` after interface changes. Aim for about 2% CPU per page and 0.1% with no window open. Rolling numbers, large shadows and constant animation cost the most.
- For any code that touches hardware, decide first how control returns to macOS if it fails halfway, then add a fault case to `Tests/e2e.sh`.
- Never use the real app list from your own Mac in screenshots or test data.

## Release checklist

1. Update the version in `Resources/Info.plist` and in both READMEs. Describe the changes in both changelogs, including whether the component must be reinstalled.
2. Run both test suites.
3. Run `Tools/package.sh` and upload the installer and checksums from `dist/` to Releases.
