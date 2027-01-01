# Android Mirroring 3.0

Use your Android phone from your Mac: its screen, notifications, text messages, calls and files.

There are two parts:

- **The Mac app** (`mac/`) needs macOS 13 or later. It contains everything it needs, so Homebrew is no longer required.
- **The Connector** (`android/`) is a small optional app for the phone (Android 8 or later). The Mac app installs it for you when you agree to it.

## Build and open it

```bash
xattr -cr ~/Downloads/AndroidMirroring && cd ~/Downloads/AndroidMirroring/mac && ./build.sh
```

This installs the app in `/Applications` and opens it. It needs Apple's command line tools, and downloads adb and scrcpy-server the first time. To make a DMG for other people, see [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Connect your phone

1. On the phone, open Settings → About phone and tap **Build number** seven times.
2. Then either:
   - **Cable:** in Developer options, turn on **USB debugging**, plug the phone in, and tap **Allow**.
   - **Wi-Fi:** in Developer options, open **Wireless debugging** and choose **Pair device with QR code**. On the Mac, choose **Pair New Phone with QR Code**.
3. When the Mac app offers to install the Connector, choose **Install** if you want replies, texting, calls and "Send to Mac".

## What works with and without the Connector

| | Without | With |
|---|---|---|
| Screen, sound, touch, keyboard, clipboard | Yes | Yes |
| Send files from Mac to phone | Yes | Yes |
| See notifications | Checked every 3 seconds | Immediately, with each app's real icon |
| Reply, clear, use notification buttons | No (clearing hides for a day) | Yes |
| Read text messages | If the phone allows it | Yes, with groups and photos |
| Send text messages | If the phone allows it, otherwise opens it on the phone | Yes, and says whether it was sent |
| Answer and decline calls | No | Yes (the sound stays on the phone) |
| What's playing, ring my phone, "Send to Mac" | No | Yes |

## Shortcuts

| | |
|---|---|
| ⌘1, ⌘2, ⌘3 | Home screen, app switcher, search apps |
| ⌘[ or Escape, or right-click | Back |
| ⌘4, ⌘5 | Notification shade, quick settings |
| ⌘+, ⌘−, ⌘0 | Larger, smaller, actual size (or drag an edge) |
| ⌘S, ⌘L, ⌘T | Screenshot, phone's own screen on or off, keep in front |
| ⌘↩ in app search | Open the app in its own resizable window |
| ⇧⌘M, ⌥⌘M | Phone window, messages and notifications |

On a trackpad, two-finger swipes turn pages and pinching zooms.

## Privacy

Everything between the phone and the Mac goes through adb, which only works after you allow that Mac on the phone. The Connector has no internet permission, and it refuses connections from other apps on the phone. Messages are saved on the Mac in a file only your user account can read. You can turn that off in Settings → Privacy.

The Google Messages tab is Google's own website, so Google's terms and privacy policy apply there.

## For developers

```bash
cd mac && swift test            # protocol and parsing tests (needs Xcode)
cd android && ./gradlew test assembleRelease
```

- `mac/Sources/MirrorCore` has the protocols and parsers, without any user interface.
- `mac/Sources/AndroidMirroring` is the app.
- `android/.../Wire.kt` and `MirrorCore/ConnectorClient.swift` are the two ends of the connection: one JSON message per line.
- scrcpy changes its protocol between versions. To move to a newer one, update `fetch-tools.sh` and `ScrcpyProtocol.swift` together.

After changing the Connector, copy `android/app/build/outputs/apk/release/app-release.apk` to `mac/Resources/Connector.apk`.

Android is a trademark of Google LLC.
