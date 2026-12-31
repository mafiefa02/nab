# Pick an area

Drag over the frozen screen. Letting go opens the editor, and Return copies the exact pixels.

## Sub-features
- `drag`: dimming, border and size label while dragging
- `exact`: right pixels, natural paste size, display colour profile
- `cancel`: Escape, right click, ⇧⌘X again, Escape while freezing
- `speed`: prints how fast a full-screen picture closes and copies
- `twice`: a quick double press opens one overlay

## How to get to it (user POV)
⇧⌘X, then drag.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run area`: all lines PASS. Look at `area-dragging.png`.

## Gotchas
- The first ⇧⌘X after launch is slower, about 150 ms against 100 ms.
- Escape sent within a few milliseconds of ⇧⌘X arrives before Cuplik has the shortcut. The scenario waits 25 ms.
