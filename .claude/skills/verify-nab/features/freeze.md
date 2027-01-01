# The screen stays frozen

From the key press until copy or cancel, the overlay and the copy show one moment.

There are two kinds of window:
- Solid, with nothing in front: cut from the still, so it is that moment exactly. Its own picture, which comes later, only gives the shape of its round corners. Glass and blurred parts count as solid, because macOS says they are, so they look as they did on screen.
- Covered, see-through or fading in: the still cannot show it whole or alone, so all of it is its own picture. Nab asks macOS for these right after the still, front to back, and the window under the pointer next. macOS takes about 40 ms for each. So it is one moment, but a little later than the still.

Nab decides this once for the whole window, also when it is on two displays. A covered window that macOS cannot capture has no picture, and picking it says that it could not be read.

## Sub-features
- `press`: the still is from the key press, and the overlay is up soon after
- `still`: with nothing highlighted, nothing on screen changes
- `hover`: a highlighted window shows the still, as soon as the overlay is up, when hovered late and for a second time
- `copy`: a copied window, area and display show the still
- `covered`: with 20 windows open, a covered window and the last one are from soon after the still
- `last`: pointing at the last of 20 windows right after the shortcut shows it whole without a long wait
- `glass`: a half clear window shows one moment, from soon after the still, and nothing of what is behind it
- `touching`: the shadow of a window beside or above it is not in the copy, also when that one has the keyboard
- `back`: after going back from the editor to choosing a window, every picture is the same as before

## How to get to it (user POV)
Play a video, press ⇧⌘X, wait, then point at the video.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run freeze`: windows count up 40 times a second. One that is not highlighted shows the still, so it tells how late the others are. Look at `freeze-hover-later.png` and `freeze-covered-later.png`: the numbers should be about the same.

These only measure and print. They are not part of a plain `verify run`.
- `_freeze-times`: when the still was taken and the overlay seen, counted from the key press
- `_freeze-cold`, `_freeze-idle`: the same right after launch, and after 30 s without a capture
- `_freeze-still`: which pixels change while nothing is highlighted
- `_freeze-memory`: how much memory the pictures of 4 and of 25 large windows take, and whether it goes away
- `_freeze-layers`: windows at different levels, and one that fills the display
- `_freeze-shadow`: only `touching`, which is also the last part of `freeze`

## Gotchas
- The screen around the target is dimmed, so the still is read during a drag over both windows, which shows it as it is. The drag ends where it began and picks nothing.
- For 0.28 s after the overlay appears, a light crosses the screen around the target, or calms down on its edge when there is none. Read other windows after that. The target itself is clear from the first frame.
- A number can reach the screen a frame or two after it was drawn, so each time is the earliest the picture can have been taken.
- macOS blinks a small dot at the top right, above every app. The check leaves it out.
- A window in plain view must equal the still in every solid pixel. The number alone is not enough, because the rest could be newer. A copy must also be as clear in every pixel as the window itself. On screen, 6 pixels around a round corner are left out, because Nab's outline runs over them.
- The still has no shadows at all, so nothing can fall on a window beside another. macOS 27 leaves them out of a picture of the display too when `ignoreShadowsSingleWindow` is set, whatever `ignoreShadowsDisplay` says.
- While the Dock is hidden, macOS does not list it. A Dock that hides itself is listed while it shows, with a window as large as the display, and every window then counts as covered.
- A covered one may be 50 ms newer for each window down to it, and 50 ms more. It may be 50 ms older, two steps of the clock, and no more.
- The still may be taken up to 200 ms after the key press, and the overlay may take 400 ms.
- Never press ⇧Tab from nothing in this scenario. The last window of all can be one of the operator's, below our backdrop.
- While macOS shows a notification, its clear window is as large as the display and every window counts as covered. Each is then its own picture, a little later than the still, and the check fails. Run it again when the notification is gone.
- A clock that stops or cannot be read fails the run, because then every picture of it would agree.
