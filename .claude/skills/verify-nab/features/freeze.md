# The screen stays frozen

From the key press until copy or cancel, the overlay and the copy show one moment.

**These checks fail today.** A window's own picture is captured when it is highlighted and again when it is picked, so a window that changes shows a later moment than the still around it.

## Sub-features
- `still`: with nothing highlighted, nothing on screen changes
- `hover`: a highlighted window shows the still, also when hovered late or for a second time
- `copy`: a copied window, area and display show the still

## How to get to it (user POV)
Play a video, press ⇧⌘X, wait, then point at the video.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run freeze`: two windows count up 40 times a second. The one that is not highlighted shows the still, so it tells how late the other one is. Look at `freeze-hover-later.png`: both numbers should be about the same.

These only measure and print. They are not part of a plain `verify run`.
- `_freeze-times`: when the still was taken and the overlay seen, counted from the key press
- `_freeze-cold`, `_freeze-idle`: the same right after launch, and after 30 s without a capture
- `_freeze-still`: which pixels change while nothing is highlighted
- `_freeze-layers`: windows at different levels, and one that fills the display

## Gotchas
- A number can reach the screen a frame or two after it was drawn, so each time is the earliest the picture can have been taken.
- macOS blinks a small dot at the top right, above every app. The check leaves it out.
- 250 ms are allowed between the still and a window's own picture. The first highlight is within that today.
