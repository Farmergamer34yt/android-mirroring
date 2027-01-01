# Publishing checklist

Checked on 31 December 2026. Store rules change, so check the links before you submit. This isn't legal advice.

## 1. Decide these first, because they're hard to change later

- **Name.** Google's [brand guidelines](https://developer.android.com/distribute/tools/promote/brand) don't allow "Android" as the name of an app. "*Something* for Android" is allowed. Set `APP_NAME` in `mac/config.sh`.
- **Mac bundle ID.** Replace `com.local.android-mirroring` in `mac/config.sh` with one based on a domain you own. Changing it resets people's settings and signs them out of the Google Messages tab.
- **Connector ID.** `app.mirroring.connector` is permanent once it's on Google Play. To change it, edit `android/app/build.gradle.kts`, the package names in the Kotlin files, and `ConnectorClient.package` on the Mac.

## 2. The Mac app

Distribute it from your own website or GitHub. The Mac App Store isn't an option: its sandbox doesn't let an app run adb.

1. Join the [Apple Developer Program](https://developer.apple.com/programs/) and create a **Developer ID Application** certificate.
2. Save your notarization login once: `xcrun notarytool store-credentials mirroring`
3. Build:
   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=mirroring ./build.sh --release
   ```
4. Open the finished DMG on a Mac that has never run the app. It should open without a warning.

## 3. The Connector

**Use your own signing key.** The key in `android/signing` has a public password and is only for testing. Create one, back it up, and set `CONNECTOR_KEYSTORE`, `CONNECTOR_STORE_PASSWORD`, `CONNECTOR_KEY_ALIAS` and `CONNECTOR_KEY_PASSWORD` when you build. Anyone who has the test version must uninstall it first.

**Installing from the Mac app** uses adb. Google's [developer verification](https://developer.android.com/developer-verification) will apply to other ways of installing apps worldwide in 2027, but adb installs are still allowed without it. Registering is still worthwhile, so that people can also install the Connector directly.

**Google Play** is optional and has a stricter review:
- Reading and sending texts needs a [permissions declaration](https://support.google.com/googleplay/android-developer/answer/9047303). Syncing texts between a phone and a laptop is one of the listed uses, subject to Google's review.
- You need a privacy policy, a data safety form, and a video of the features. If the texting permissions are refused, remove `READ_SMS` and `SEND_SMS` from the manifest. Replies still work through notifications.

## 4. Things to have checked

- **adb.** Its source code is under the Apache licence, but the ready-made adb in this app comes from Google's platform tools, which have their own terms. scrcpy ships the same file. Before selling the app, ask a lawyer, or build adb from source.
- **The Google Messages tab.** It shows Google's website with changed colours and hidden banners. Google hasn't approved that, and it can break whenever the site changes. For a public release, think about opening the site unchanged, or leaving the tab out now that All Chats can send and reply.
- **Apple's names.** Don't use "iPhone Mirroring" or Apple's icons to advertise the app. The old icon looked like Apple's Messages icon, so it has been replaced.

## 5. Test before each release

With a real phone, ideally one Pixel and one Samsung:
- Pair by QR code, by 6-digit code and by cable. Unplug the cable while mirroring.
- Rotate, resize, swipe, pinch, type "é" and an emoji, and copy and paste both ways.
- Open an app in its own window and resize it.
- Install the Connector, reply to a WhatsApp message and an RCS message, and send a long text.
- Receive a call, and decline it from the Mac.
- Share a photo and a link with "Send to Mac". Use the Clipboard to Mac tile.
- Record the screen for a minute with music playing, and turn the phone halfway. Check that picture and sound stay together.
- In Phone Files, open a photo, drag a file in, and delete it again.
- Put the Mac to sleep for a minute, then wake it.
