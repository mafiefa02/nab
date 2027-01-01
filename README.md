<div align="center">

<img src="docs/media/icon.png" width="112" alt="">

# Nab

**Take a piece of your screen. Mark it up. Paste it.**

A small Mac app for screenshots. Press one shortcut, and the screenshot is on your clipboard.<br>
No files pile up on your desktop.

[**Download for Mac**](https://github.com/mafiefa02/nab/releases/latest) · macOS 26 or later

<img src="docs/media/hero.gif" width="100%" alt="Nab freezes the screen. A window is picked, then an arrow, a text and a blur are added. Return copies the screenshot, and it is pasted into a note.">

<sub>A real recording of Nab. Only the keys at the bottom are added, to show what is pressed.</sub>

</div>

## How it works

1. Press **⇧⌘X**. The screen freezes.
2. Click a window, or drag an area.
3. Add a text, an arrow, a box or a blur, if you want one.
4. Press **Return**. The screenshot is on your clipboard.

## The screen holds still while you pick

Nab freezes the screen the moment you press ⇧⌘X. An open menu, a tooltip or a hover state stays as it was, so you can capture the things that close when you move the pointer.

Click a window, and you get all of it, even when another window covers part of it. Or drag, and take only the area you need.

<p>
<img src="docs/media/pick-window.png" width="49%" alt="The frozen, dimmed screen. A light surrounds the window under the pointer, which another window partly covers.">
<img src="docs/media/pick-area.png" width="49%" alt="The frozen, dimmed screen. A dragged area is lit, with its size next to the pointer.">
</p>

## Marks that say what you mean

Text, Arrow, Box and Blur are on the keys **1** to **4**. Press **C** for the next colour. Press **O** for an outline that keeps a mark readable on any background.

Blur paints solid blocks over the area. Nothing of what was there is left in the screenshot, so nobody can recover it.

<img src="docs/media/markup.png" width="100%" alt="The editor with its toolbar. The screenshot has a box around a number, an arrow with the text Best day yet, and a blur over an access token.">

Then press Return. This is what you paste, with clear corners:

<div align="center">
<img src="docs/media/copied.png" width="480" alt="The copied screenshot of the window, with its marks and transparent corners.">
</div>

## Hands on the keyboard

You can do all of it without the mouse.

<img src="docs/media/keyboard.gif" width="100%" alt="Tab steps through the windows, Return picks one, Return copies it, and it is pasted into a note.">

| To | Press |
| --- | --- |
| Pick a window | Tab, then Return |
| Pick an area | Arrows to move, Space to start, arrows to size, Space to finish |
| Take the whole display | ⇧Return |
| Choose a tool | 1 Text, 2 Arrow, 3 Box, 4 Blur |
| Copy and close | Return |

The [guide](docs/guide.md) lists every key.

## Copy it again next week

Nab keeps what you copied for a month. Choose **Screenshots…** in the menu of Nab's menu bar icon, select one or more, and press Return to copy them again.

Nab saves only the finished screenshot. It never saves what is under a blur, or a capture that you cancelled.

<div align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/media/screenshots-dark.png">
<img src="docs/media/screenshots.png" width="760" alt="The Screenshots window, with past screenshots grouped by day.">
</picture>
</div>

## Four settings

Change the shortcut. Keep screenshots for a day, a week or a month, or not at all. Hide the menu bar icon, and the shortcut still captures. Start Nab when you log in.

<div align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/media/settings-dark.png">
<img src="docs/media/settings.png" width="520" alt="The Settings window with its four settings.">
</picture>
</div>

## Your screenshots stay on your Mac

Nab has no account and no server. Screenshots are in a folder that only your user account can read. Nab uses the network for one thing, which is to look for a new version. For that it reads one file from GitHub. The request names the version you have, and nothing about you or your screenshots.

## Install

Nab needs macOS 26 or later.

1. Download `Nab.zip` from the [latest release](https://github.com/mafiefa02/nab/releases/latest) and open it.
2. Move Nab to your Applications folder. Nab cannot update itself from the Downloads folder.
3. Open Nab. macOS says that it cannot check the app, because Nab has no Apple certificate.
4. Open System Settings, go to **Privacy & Security**, and choose **Open Anyway**. You do this once.

On first launch, a window leads you through the Screen Recording permission. It ends with a card to practise on, up to your first copied screenshot.

<div align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/media/onboarding-dark.png">
<img src="docs/media/onboarding.png" width="420" alt="The practice card of the setup window. It says: Capture this card.">
</picture>
</div>

After that, Nab updates itself while you are away from your Mac, and never during a capture.

## Learn more

- [Use Nab](docs/guide.md) has every key and setting, and says how updates and the permission work.
- [Nab's brand](docs/brand.md) has the look and the tone of voice.
- [Release Nab](docs/release.md) says how a release is made.

## Build it yourself

You need Xcode 26 or later.

```
make app      # builds build/Nab.app
make install  # builds, then copies it to /Applications
make test
```

A copy that you build yourself does not update itself.

To make the screenshots and films on this page again, run `.claude/skills/verify-nab/verify showcase`. It needs `ffmpeg`, and it takes over the screen while it runs.
