# Nab

A small Mac app for screenshots. Press **⇧⌘X**, pick a window, an area or the whole screen, mark it up, and press **Return** to copy it. It lives in the menu bar and saves no files.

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
| Return or ⌘C | Copy and close |
| Escape | Stop typing, or close without copying |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⇧Return | New line in a text |

Click a text to edit it, or drag it to move it. To pick a new area, drag outside the picture before you add any marks.

**Move the pointer by keyboard:** arrow keys move it, and it speeds up while held. ⇧ with an arrow jumps 50 points. Space is the mouse button: press once to hold, again to let go.

Blur paints solid blocks over the area. Their colour comes from just outside it, so nothing of what was there is left in the copy.

## Build and install

Needs macOS 26 or later and Xcode 26 or later. The look and the tone of voice are in [docs/brand.md](docs/brand.md).

```
make app      # builds build/Nab.app
make install  # builds, then copies it to /Applications
make test
```

## Other apps that use ⇧⌘X

Only one app can use the shortcut well. If another one has it, turn it off there. The Nab menu shows a note when macOS reports the clash, but macOS does not always do so, and then both apps react.

## Permission

Nab needs **Screen Recording**. Press ⇧⌘X once and follow the message, or turn on Nab in System Settings, under Privacy & Security > Screen & System Audio Recording. Then quit Nab and open it again.

The app is signed without a certificate, under the fixed name `com.mafiefa.nab`, so macOS keeps the permission after a rebuild; the tradeoff is that another app on this Mac that claims the same name would match it too. To sign with a certificate instead, run `make app SIGN_ID="Your Identity"`.
