# 3.1

## New
- **Screen recording** (⌥⌘R, or the toolbar). Saves the phone's picture and sound to Movies as a QuickTime movie, at the quality you see. Turning the phone starts a second file.
- **Phone Files** (⇧⌘F). Browse the phone's storage, open files, copy them to Downloads, drag files in, make folders and delete.
- **Sign-in codes.** A notification with a one-time code gets a Copy button, also in the menu bar. Settings can copy codes automatically; this is off at first.
- **Clipboard to Mac**, a Quick Settings tile in the Connector.
- **Watch Only** (View menu) keeps clicks and typing from reaching the phone, for demonstrations.
- Copy a screenshot to the clipboard (⇧⌘S).
- A warning when the phone's battery falls to 20% and 10%.
- Pause banners for an hour from the menu bar.
- Settings for 30, 60 or 120 frames per second and for opening at login, and a Phone Details button.

## Problems fixed
- Sending a file to the phone replaced any file in Downloads with the same name. The new file now gets a number.
- The app tried a saved Wi-Fi address only once, so a phone that came back to the network stayed disconnected until you reopened the app.
- After stopping and restarting Ring My Phone, the first ring's timer made the second one look finished.
- Photos with a space or # in their name could be missing from the phone's gallery after being sent.

# 3.0

## Problems fixed

**Serious**
- The 2.7 source didn't compile: `switchToMode` exposed a private type.
- Homebrew's scrcpy changes its protocol between versions, and this app's settings and scrolling no longer matched. The app now ships one tested version (5.2).
- adb commands with more than 64 KB of output, such as a full message list, froze until they timed out, so messages often didn't load.
- Sending a text could report success when it had failed, and could try up to eight times, risking duplicates. It now tries once and checks the actual result.
- Sent messages always said "Delivered". They now say only what's known: Sending, Sent, or why not.
- Without a usable timestamp, the same notifications counted as new every two seconds and could show banners again and again.
- The list of nearby phones was rebuilt every two seconds, which erased the pairing code while you typed it.
- A phone on USB could be switched to Wi-Fi and back every few seconds.

**Other**
- Conversations jumped to the bottom every six seconds while you were reading.
- All messages were fetched again every six seconds, and the whole window was redrawn.
- RCS messages disappeared from All Chats when the same person also had an SMS conversation.
- Files that took over a minute to send were cut off.
- Typing an accented letter or emoji replaced the phone's clipboard.
- Opening an app could change the phone's rotation setting, and failing to open one opened Messages instead.
- Notifications with more than one line of text showed as "String (…".
- Sound stopped when you connected headphones.
- Two sessions, or scrcpy itself, could collide on the same port.
- Ending a session could freeze the app for two seconds.
- The drawn camera hole covered part of the phone's picture.
- The saved copy of your messages had no access limits of its own. Only your user account can open it now.
- A link check in the Google Messages tab accepted look-alike addresses.
- Closing the Messages window quit the app even while the phone was open.

## New

**Like iPhone Mirroring**
- The app opens on the phone's screen, and the phone's own screen stays off while you use it.
- Drag an edge to resize. ⌘1, ⌘2 and ⌘3 go to the Home Screen, app switcher and app search.
- Swipe between pages and pinch to zoom on a trackpad.
- Open one app in a resizable window of its own.
- The clipboard is shared both ways. Anything a password manager marks as private isn't sent.
- Things in progress, such as deliveries and directions, show in the menu bar.
- Optional Touch ID.
- It reconnects by itself after sleep, and when the phone moves between USB and Wi-Fi.

**With the Connector on the phone**
- Reply to notifications, clear them, and use their buttons.
- Send texts with a real sent-or-failed result. Group chats and photos appear too.
- Answer and decline calls.
- "Send to Mac" in the phone's share menu, for files, links and text.
- Controls for what's playing, and a button that makes the phone ring.

**Around the app**
- No Homebrew. adb, scrcpy-server and the Connector are inside the app.
- A settings window, a menu bar item, and banners you can turn off for each app.
- Typing in any language, including accents and emoji.
- Attachments in the Google Messages tab can be saved.
- A new icon, drawn for this app.

## Changed on purpose
- The app opens on the phone screen instead of Messages (Settings → General).
- The phone's own screen is off while mirroring, and the row of messaging apps is hidden (Settings → Phone Screen). If you had chosen either setting before, your choice is kept.
- ⌘3 searches apps. Back is now ⌘[.
