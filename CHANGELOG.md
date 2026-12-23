# Changelog

English · [简体中文](docs/zh-CN/changelog.md)

Installers for every version are on the [Releases](../../releases) page. Use the latest version; earlier ones are kept as an archive.

## [3.3] - 2026-12-24

### Added
- English interface. Choose English, Simplified Chinese or Match System in Settings → Appearance. The main window, menus and menu bar panel change right away, with no restart.
- Dates, app names, notifications and fan control messages follow the selected language.

### Changed
- The overheating log now stores each app's location instead of its name, so names can be shown in either language. Older entries are still readable.
- The preset formerly described as "Max Cooling" is called Cool in the interface. Its curve is the same.

The fan control component is unchanged. No reinstall is needed when upgrading from 3.1 or later.

## [3.2.1] - 2026-12-23

### Fixed
- An app with a throttling policy that launched after the Apps page was opened kept showing as "not running".

### Changed
- `install.sh` rebuilds automatically when the source has changed, so it no longer installs an outdated build.
- Screenshots use demo data.

### Added
- Packaging script, automated builds and full documentation.

The fan control component is unchanged. No reinstall is needed when upgrading from 3.1 or 3.2.

## [3.2] - 2026-12-23

### Improved
- Much lower resource use: CPU dropped from 0.60% to 0.13% in the menu bar and from 9.3% to 3.0% on the Overview page.
- Sampling slows down and drawing stops while the window is out of sight. Fan animation runs only when the window is in front.

### Fixed
- An occasional crash on the Apps page.

The fan control component is unchanged.

## [3.1] - 2026-12-23

### Fixed
- "Fan control blocked" appearing after the component was installed. There were two causes: the written value was read back too early and treated as a failure, or macOS was controlling the fans and had to be asked to yield first. Both cases are now handled.

### Changed
- If taking over the fans fails, control returns to macOS, the reason is logged and ThermalGuard tries again after a minute.

**Upgrade note:** reinstall the fan control component once from Settings.

## [3.0] - 2026-12-23

### Added
- Redesigned interface: sidebar with live readings, temperature gauge, realistic internals view, and light and dark themes.
- Keyboard shortcuts ⌘1–⌘4 and ⌘,.

### Known issues
- May be unable to take over the fans on M4 Pro. Use 3.1 or later.

## [2.0] - 2026-12-23

### Added
- Main window with five pages: Overview, Fan curve, Apps, History and Settings.
- 7-day temperature history, overheating log, draggable custom curve, per-app throttling policies and a Low Power Mode switch.

### Known issues
- Same as 3.0.

## [1.0] - 2026-12-23

### Added
- First version: temperature in the menu bar, three fan modes, three preset curves, and a ranking of heat-generating apps with throttling.

### Known issues
- Same as 3.0.

---

The source of 1.0 and 2.0 was restored from development records, and every installer was rebuilt from its matching source. App names in the demo data were changed in versions 2.0 to 3.2. Features are not affected.

[3.2.1]: ../../releases/tag/v3.2.1
[3.2]: ../../releases/tag/v3.2
[3.1]: ../../releases/tag/v3.1
[3.0]: ../../releases/tag/v3.0
[2.0]: ../../releases/tag/v2.0
[1.0]: ../../releases/tag/v1.0
