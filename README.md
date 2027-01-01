# Nab

A small Mac app for screenshots. Press **⇧⌘X**, pick a window, an area or the whole screen, mark it up, and press **Return** to copy it. It lives in the menu bar, unless you turn that off, and keeps what you copied, so you can copy it again.

## Use

The screen freezes when you press ⇧⌘X, so open menus and tooltips stay in the picture.

**Pick**

| | Mouse | Keyboard |
| --- | --- | --- |
| Window | Click it | Tab or ⇧Tab to step through windows, then Return |
| Area | Drag | Arrows to move, Space to start, arrows to size, Space or Return to finish |
| Whole display | | ⇧Return |
| Cancel | Right click | Escape |

A window is captured whole, with clear corners, even when another window covers part of it. A window that lies across two displays is cut to the one that shows most of it.

**Mark up**

| Key | |
| --- | --- |
| 1, 2, 3, 4 | Text, Arrow, Box, Blur |
| C | Next colour |
| O | Outline on or off, for the next text, arrow or box |
| Return or ⌘C | Copy and close |
| Escape | Stop typing, or close without copying |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⇧Return | New line in a text |

Click a text to edit it, or drag it to move it. To pick a new area, drag outside the picture before you add any marks.

**Move the pointer by keyboard:** arrow keys move it, and it speeds up while held. ⇧ with an arrow jumps 50 points. Space is the mouse button: press once to hold, again to let go.

Blur paints solid blocks over the area. Their colour comes from just outside it, so nothing of what was there is left in the copy.

## Past screenshots

Choose **Screenshots…** in the menu of Nab's menu bar icon, or open Nab again from Spotlight.

While a window of Nab is open, Nab also has a Dock icon and its own menus. Click the icon, or open Nab again, to bring back a window that is minimized, hidden or behind others.

| Key | |
| --- | --- |
| Arrows | Select. Add ⇧ for more, or ⌘A for all |
| Return or ⌘C | Copy and close |
| Space | Show large, and back |
| ⌫ | Delete |
| ⌘Z | Bring back what you deleted, until you close the window |
| ⌘, | Settings |
| Escape | Close |

Nab saves only the finished picture, exactly as it was copied. It never saves the picture under a blur, the marks on their own, or a capture that you cancelled.

Pictures stay for a month and take up to 500 MB, and the oldest go first. In **Settings** you can choose a day, a week or not to keep them at all. When less than 1 GB is free on your disk, Nab still copies but saves nothing new.

They are in `~/Library/Application Support/com.mafiefa.nab/Screenshots`, which only your user account can read and which Time Machine skips.

## Without the menu bar icon

Turn off **Show in menu bar** in **Settings** to hide the icon. The shortcut still captures. To get to Settings, open Nab again and press ⌘,.

## Install

Nab needs macOS 26 or later.

1. Download `Nab.zip` from the [latest release](https://github.com/mafiefa02/nab/releases/latest) and open it.
2. Move Nab to your Applications folder. Nab cannot update itself from the Downloads folder.
3. Open Nab. macOS says that it cannot check the app, because Nab has no Apple certificate.
4. Open System Settings, go to **Privacy & Security**, and choose **Open Anyway**. You do this once.

## Updates

Nab looks for a new version once a day and downloads it. It installs the update when you have been away from your Mac for five minutes and nothing of Nab is open, or when you quit Nab. To install it at once, choose **Restart to Update** in Nab's menu. Nab never restarts during a capture.

In **Settings** you can choose what you get:

| Updates | |
| --- | --- |
| Stable | Versions that ran as a nightly first |
| Nightly | The newest code, every night. It can have bugs. |
| Off | Nothing, until you choose **Check for Updates…** in Nab's menu |

A version that Nab has already found is still installed after you change this.

To look for a new version, Nab reads one file from GitHub. The request names the version you have, and nothing about you or your screenshots.

## Build it yourself

You need Xcode 26 or later. The look and the tone of voice are in [docs/brand.md](docs/brand.md).

```
make app      # builds build/Nab.app
make install  # builds, then copies it to /Applications
make test
```

A copy that you build yourself does not update itself. [docs/release.md](docs/release.md) says how a release is made.

## Other apps that use ⇧⌘X

Only one app can use the shortcut well. If another one has it, turn it off there or choose different keys in **Settings**. The menu of Nab's menu bar icon shows a note when macOS reports the clash, but macOS does not always do so, and then both apps react. During onboarding, Nab names the other app when its window opens too.

## Permission

Nab needs **Screen Recording**. On first launch a window opens that leads you through it, up to your first copied picture. If macOS quits Nab, onboarding continues where it stopped. **Getting Started…** in the Nab menu opens the window again. The switch itself is in System Settings, under Privacy & Security > Screen & System Audio Recording.

The app is signed without a certificate, under the fixed name `com.mafiefa.nab`, so macOS keeps the permission after a rebuild; the tradeoff is that another app on this Mac that claims the same name would match it too. To sign with a certificate instead, run `make app SIGN_ID="Your Identity"`.
