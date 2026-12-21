# ExtBrightness

A tiny macOS menu bar app for controlling the brightness of an external display, with an optional mode that follows the MacBook's ambient light sensor.

## Features

- Menu bar slider that sets the external display's brightness (the same control as System Settings → Displays)
- **Follow ambient light** switch: reads the built-in ambient light sensor directly and adjusts the external display automatically
- Smooth transitions (up to ~10% per second) instead of sudden jumps
- Independent of the built-in display: changing the MacBook's brightness with the keyboard does not affect the external display
- Dragging the slider while following re-calibrates the mapping to your preference under the current lighting

## Requirements

- A MacBook with an ambient light sensor (for the follow mode)
- An external display whose brightness macOS can control — if System Settings → Displays shows a brightness slider for it, this app can control it too
- Xcode Command Line Tools (`xcode-select --install`) to build

Tested on macOS 27 with an Apple M1 Pro MacBook Pro.

## Build and Install

```bash
./build.sh
```

This compiles `main.swift`, installs the app to `~/Applications/ExtBrightness.app` (ad-hoc signed), and (re)launches it. A sun icon appears in the menu bar.

### Launch at Login

Create `~/Library/LaunchAgents/asia.boozer.ExtBrightness.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>asia.boozer.ExtBrightness</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>/Users/YOU/Applications/ExtBrightness.app</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
```

Replace `YOU` with your user name, then load it:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/asia.boozer.ExtBrightness.plist
```

## How Follow Mode Works

Human brightness perception is roughly logarithmic, so the target brightness is:

```
brightness = log10(1 + lux) × ratio      (clamped to 10%–100%)
```

- Turning the switch on records `ratio` from the current external brightness and current light level.
- While following, dragging the slider records a new `ratio`, so your manual adjustment becomes the new baseline.
- The sensor is checked every 2 s. When the target differs by more than 2%, the display moves 1% every 0.1 s until it gets there, then drops back to the 2 s check. Differences under 2% are ignored to avoid flicker from sensor noise. Idle CPU usage is about 0.02%.

Settings are stored in `UserDefaults` (`asia.boozer.ExtBrightness`: `follow`, `luxRatio`).

## Limitations

- Uses private macOS APIs (`DisplayServices` for brightness, `IOHIDEventSystemClient` for the light sensor); a future macOS update may break it.
- Controls only the first external display.
- The sensor sits near the camera: covering it dims the external display, and with the lid closed its reading no longer reflects the room.
- Brightness changes made in System Settings are not recorded as a new baseline; follow mode will gradually move back to its target.

## Uninstall

```bash
launchctl bootout gui/$(id -u)/asia.boozer.ExtBrightness
rm ~/Library/LaunchAgents/asia.boozer.ExtBrightness.plist
rm -rf ~/Applications/ExtBrightness.app
defaults delete asia.boozer.ExtBrightness
```

## License

[MIT](LICENSE)
