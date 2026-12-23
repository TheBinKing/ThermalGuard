# Known issues

English · [简体中文](zh-CN/known-issues.md)

## Compatibility

| Mac | Status |
|---|---|
| MacBook Pro 16-inch, M4 Pro, macOS 15.1 | Fully tested |
| Other M1, M2 and M4 Macs with fans | Not tested. Sensor names are very likely the same |
| M3 family | Not tested. Performance core sensors may have different names, so the hottest point may be missed. **Use monitoring only and do not install the fan control component** |
| MacBook Air and other fanless Macs | Do not install the fan control component. It would restart repeatedly |
| Intel Macs | Not supported |

## Open issues

1. **The component is not verified before installation.** See [Security](../SECURITY.md). The plan is to move to Apple Developer ID signing, notarization and the system installation API (`SMAppService`).
2. **Deleting the app leaves the component running.** Uninstall it from Settings first.
3. **The log says the fans were released even if the release failed.** This only happens if a hardware write fails at the moment of quitting or uninstalling.
4. **On fanless Macs, the component restarts repeatedly**, and the app still suggests installing it.
5. **A second user on the same Mac** sees "Not responding, please reinstall". Reinstalling moves control to that user.
6. **If installing the component fails**, the message appears only on the Settings page.
7. The large temperature figure is smoothed, so it runs a few seconds behind the component readings.
8. If the app crashes, throttled apps stay throttled until they are restarted.
9. The component's log has no size limit.
10. The Low Power Mode switch applies to both battery and power adapter, and overrides an "Only on Battery" setting.
11. After you switch languages, the app name next to the Apple menu changes the next time ThermalGuard opens. macOS reads it only at launch.
12. The component's log and its command-line messages are in Chinese. Messages shown in the app follow the selected language.

## Not available yet

First-run guide, automatic updates and full VoiceOver support.

## Not yet verified on hardware

Taking over the fans again after sleep, sustained full load, and the Low Power Mode switch in the app.
