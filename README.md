# Android Mirroring

[![Build](https://github.com/Farmergamer34yt/android-mirroring/actions/workflows/build.yml/badge.svg)](https://github.com/Farmergamer34yt/android-mirroring/actions/workflows/build.yml)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black) ![Android 8+](https://img.shields.io/badge/Android-8%2B-3DDC84) ![Swift](https://img.shields.io/badge/Swift-5.9-F05138) ![Kotlin](https://img.shields.io/badge/Kotlin-2.2-7F52FF)

Use your Android phone from your Mac: its screen, notifications, text messages, calls and files. It's iPhone Mirroring for everyone with an Android phone, written in Swift and Kotlin without third-party Swift or Kotlin libraries.

## Highlights

- **Live phone screen** with touch, keyboard, trackpad gestures and sound. The phone's own screen stays off.
- **Record the screen and sound** to a QuickTime movie, without re-encoding. One click in the toolbar.
- **Phone files** in a window: open, copy, add and delete, with drag and drop.
- **Notifications and texts** you can answer from the Mac. Sign-in codes get a **Copy** button.
- **Single apps in their own windows**, resizable like any Mac window.
- **Clipboard both ways**, calls, media controls, ring my phone, and "Send to Mac" from any Android app.

## How it fits together

```mermaid
flowchart LR
  subgraph Mac["Mac app (Swift, AppKit)"]
    UI[Windows, menus, banners] --> Core[MirrorCore<br/>protocols, parsers, movie writer]
  end
  subgraph Phone["Android phone"]
    Server[scrcpy-server<br/>H.264 video, PCM sound, input]
    Connector[Connector app, Kotlin<br/>notifications, SMS, calls, sharing]
  end
  Core <-->|adb over USB or Wi-Fi| Server
  Core <-->|JSON lines over adb| Connector
```

Parts worth a look:

- [`MovieWriter.swift`](mac/Sources/MirrorCore/MovieWriter.swift) writes a QuickTime movie byte by byte from the live H.264 and PCM streams. Its test decodes the result with ffmpeg.
- [`ScrcpyProtocol.swift`](mac/Sources/MirrorCore/ScrcpyProtocol.swift) is a native client for scrcpy's video, audio and control protocol.
- [`ConnectorServer.kt`](android/app/src/main/java/app/mirroring/connector/ConnectorServer.kt) lets only the phone's own adb connect, so other apps on the phone can't.

There are two parts:

- **The Mac app** (`mac/`) needs macOS 13 or later. It contains everything it needs, so Homebrew is no longer required.
- **The Connector** (`android/`) is a small optional app for the phone (Android 8 or later). The Mac app installs it for you when you agree to it.

## Build and open it

```bash
git clone https://github.com/Farmergamer34yt/android-mirroring.git
cd android-mirroring/mac && ./build.sh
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
| Record the screen, browse the phone's files | Yes | Yes |
| Copy sign-in codes from notifications | Yes | Yes |
| See notifications | Checked every 3 seconds | Immediately, with each app's real icon |
| Reply, clear, use notification buttons | No (clearing hides for a day) | Yes |
| Read text messages | If the phone allows it | Yes, with groups and photos |
| Send text messages | If the phone allows it, otherwise opens it on the phone | Yes, and says whether it was sent |
| Answer and decline calls | No | Yes (the sound stays on the phone) |
| What's playing, ring my phone, "Send to Mac", Clipboard to Mac tile | No | Yes |

## Shortcuts

| | |
|---|---|
| ⌘1, ⌘2, ⌘3 | Home screen, app switcher, search apps |
| ⌘[ or Escape, or right-click | Back |
| ⌘4, ⌘5 | Notification shade, quick settings |
| ⌘+, ⌘−, ⌘0 | Larger, smaller, actual size (or drag an edge) |
| ⌘S, ⇧⌘S, ⌥⌘R | Save a screenshot, copy a screenshot, start or stop recording |
| ⇧⌘F | Phone files |
| ⌘L, ⌘T | Phone's own screen on or off, keep in front |
| ⌘↩ in app search | Open the app in its own resizable window |
| ⇧⌘M, ⌥⌘M | Phone window, messages and notifications |

On a trackpad, two-finger swipes turn pages and pinching zooms.

## Privacy

Everything between the phone and the Mac goes through adb, which only works after you allow that Mac on the phone. The Connector has no internet permission, and it refuses connections from other apps on the phone. Messages are saved on the Mac in a file only your user account can read. You can turn that off in Settings → Privacy.

Recordings are saved in your Movies folder and include whatever the phone shows, so check them before sharing. Copied sign-in codes are marked as private, so clipboard managers that respect the mark don't keep them.

The Google Messages tab is Google's own website, so Google's terms and privacy policy apply there.

## For developers

```bash
cd mac && swift test            # protocol, parsing and movie tests (macOS or Linux; install ffmpeg for the movie test)
cd android && ./gradlew test assembleRelease
```

- `mac/Sources/MirrorCore` has the protocols and parsers, without any user interface.
- `mac/Sources/AndroidMirroring` is the app.
- `android/.../Wire.kt` and `MirrorCore/ConnectorClient.swift` are the two ends of the connection: one JSON message per line.
- scrcpy changes its protocol between versions. To move to a newer one, update `fetch-tools.sh` and `ScrcpyProtocol.swift` together.

After changing the Connector, copy `android/app/build/outputs/apk/release/app-release.apk` to `mac/Resources/Connector.apk`.

Android is a trademark of Google LLC.
