# The screen stays frozen

From the key press until copy or cancel, the overlay and the copy show one moment.

A window with nothing in front of it is cut from the still, so it is that moment exactly. The still cannot show a covered window whole. Nab asks macOS for the picture of every window right after the still, front to back, and macOS takes about 36 ms for each. So a covered window is a little newer, and the more windows are in front of it, the newer it is.

## Sub-features
- `press`: the still is from the key press
- `still`: with nothing highlighted, nothing on screen changes
- `hover`: a highlighted window shows the still, as soon as the overlay is up, when hovered late and for a second time
- `copy`: a copied window, area and display show the still
- `covered`: with 20 windows open, a covered window and the last one are from soon after the still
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
- `_freeze-layers`: windows at different levels, and one that fills the display

## Gotchas
- A number can reach the screen a frame or two after it was drawn, so each time is the earliest the picture can have been taken.
- macOS blinks a small dot at the top right, above every app. The check leaves it out.
- A window in plain view must show the very number of the still. A covered one may be 50 ms newer for each window down to it, and 50 ms more.
- The still may be taken up to 200 ms after the key press.
- A clock that stops or cannot be read fails the run, because then every picture of it would agree.
