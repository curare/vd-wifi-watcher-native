# vd-wifi-watcher Native Menu Bar App

A native macOS menu bar application that automatically disables Wi-Fi when [Virtual Desktop Streamer](https://www.vrdesktop.net/) launches and restores it when the streamer quits.

**For non-technical users:** Download the `.app`, drag to Applications, double-click. Done.

## The Problem

On macOS, when both Wi-Fi and Ethernet are active on the same subnet, Virtual Desktop Streamer fails to detect the Ethernet connection. The streamer's About page shows **"PC Ethernet: No"** even though the Ethernet adapter is connected and responding.

The root cause: VD enumerates active `en*` interfaces and latches onto the Wi-Fi one (typically `en0`) because it appears first or has an active address on the LAN subnet. Disabling Wi-Fi removes the competing interface, which is the only reliable workaround.

## How It Works

This is a **menu bar app** with a background watcher:

1. **Menu bar icon** shows watcher status (green = running, red = stopped)
2. **Click the icon** to access the menu and preferences
3. **Preferences window** lets you:
   - Toggle "Run on startup" (auto-enable/disable watcher at login)
   - Toggle "Show in dock" (hide/show app in dock)
   - View logs (open log file in default app)
   - Uninstall (with confirmation)

4. **Background watcher** runs invisibly under launchd:
   - Monitors for VD Streamer launch/termination
   - Disables Wi-Fi when VD launches (if it was on)
   - Restores Wi-Fi when VD quits (if watcher disabled it)
   - Logs all events to `/tmp/vd-wifi-watcher-native.log`

## Installation

### Option 1: From Released .app Bundle (Easiest)

1. Download `vd-wifi-watcher-native.zip` from Releases
2. Extract the `.zip` file
3. Drag `vd-wifi-watcher-native.app` to `/Applications/`
4. Double-click the app in Applications folder
5. Preferences window opens - toggle "Run on startup" and close

Done. The watcher is installed and running.

### Option 2: Build from Source

```bash
git clone https://github.com/YOUR_REPO/vd-wifi-watcher-native.git
cd vd-wifi-watcher-native
./build.sh
```

The app bundle will be at `.build/release/vd-wifi-watcher-native.app`

To install:
```bash
cp -r .build/release/vd-wifi-watcher-native.app /Applications/
open /Applications/vd-wifi-watcher-native.app
```

## Using the App

### Menu Bar Icon

- **Green dot** - Watcher is running and monitoring VD Streamer
- **Red dot** - Watcher is stopped or not yet installed

### Menu (Click the Icon)

```
⚙️
├─ Status: Running/Stopped/Not Installed
├─ Open Preferences...
└─ Quit
```

### Preferences Window

**Status Section:**
- Shows current watcher status (Running/Stopped/Not Installed)
- Shows last log entry for context

**Settings Section (if installed):**
- ✓ **Run on startup** - Enable automatic start when you log in
- ✓ **Show in dock** - Show app in dock (default: hidden in menu bar only)

**Action Buttons:**
- **Install** - Install the watcher and register with launchd (if not already installed)
- **View Logs** - Open the log file in your default text viewer
- **Uninstall** - Remove the watcher with confirmation

### Logs

To view logs manually:
```bash
tail -f /tmp/vd-wifi-watcher-native.log
```

Example log output:
```
[2026-04-20T21:48:36Z] Started vd-wifi-watcher-native (PID: 12345)
[2026-04-20T21:48:36Z] Watching for VD Streamer to launch
[2026-04-20T21:50:15Z] Detected VD Streamer launch
[2026-04-20T21:50:15Z] VD launched — Wi-Fi disabled
[2026-04-20T22:15:30Z] Detected VD Streamer termination
[2026-04-20T22:15:30Z] VD quit — Wi-Fi restored
```

## Uninstallation

### Via the App

1. Click the menu bar icon
2. Select "Open Preferences..."
3. Click "Uninstall..."
4. Confirm in the dialog
5. The watcher is removed and all files cleaned up

### Via Terminal

```bash
launchctl unload ~/Library/LaunchAgents/local.vd-wifi-watcher-native.plist
rm -f ~/Library/LaunchAgents/local.vd-wifi-watcher-native.plist
rm -rf ~/Library/Application\ Support/vd-wifi-watcher-native
rm -f /tmp/vd-wifi-watcher-native.log
```

## Troubleshooting

### App won't start

Make sure the `.app` file has execute permissions:
```bash
chmod +x /Applications/vd-wifi-watcher-native.app/Contents/MacOS/vd-wifi-watcher-native
```

### Preferences window won't open

Try restarting the app:
1. Click the menu bar icon
2. Select "Quit"
3. Open the app again from Applications

### Watcher shows as "Stopped" but I just installed it

Give it a moment - launchd may take a few seconds to load. The status updates automatically every 2 seconds.

### Wi-Fi control commands fail

Verify you have the required permissions:
```bash
id -G | grep -q 80 && echo "admin group OK" || echo "NOT in admin group"
```

You must be in the `admin` group (80) to control Wi-Fi via `networksetup`.

### Check logs

Open the preferences window and click "View Logs..." to see the most recent entries and errors.

## Requirements

- macOS 11 (Big Sur) or later
- Virtual Desktop Streamer for macOS
- Ethernet adapter (USB-C, Thunderbolt, or built-in)
- Wi-Fi on the default `en0` interface
- User must be in the `admin` group (to control Wi-Fi)

## Comparison with CLI Version

This is the **menu bar app** version. If you prefer a transparent bash script instead, see [vd-wifi-watcher](https://github.com/YOUR_ORG/vd-wifi-watcher) (the CLI version).

| Aspect | Menu Bar App (This) | CLI Script |
|--------|---------------------|-----------|
| **Installation** | Double-click `.app` | Run `install.sh` in terminal |
| **Process Detection** | NSWorkspace notifications (event-driven) | Poll every 5 seconds |
| **Transparency** | UI-based management | Shell script visible |
| **Target Users** | Non-technical | Technical/power users |
| **Startup Control** | Toggle in preferences | launchd plist edit |

## Architecture

The app consists of:

1. **Menu Bar Management App**
   - SwiftUI interface
   - Preferences window
   - Status monitoring
   - Install/uninstall UI

2. **Background Watcher** (embedded)
   - Monitors VD Streamer via NSWorkspace notifications
   - Controls Wi-Fi via `networksetup`
   - Logs to `/tmp/vd-wifi-watcher-native.log`
   - Runs under launchd when installed

Both are packaged into a single `.app` bundle.

## License

MIT

## Support

For issues or feature requests, open an issue on GitHub.

---

**Alternative:** If you prefer a command-line tool, check out the [CLI version](https://github.com/YOUR_ORG/vd-wifi-watcher).
