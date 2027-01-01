# The light around the target

From the shortcut until the editor opens, a light in the colours of Nab shows that a capture is under way.

## Sub-features
- `entrance`: the light closes in from the edge of the display onto the target, once per capture
- `window`, `area`: a ring and a glow around the target, and a dark line between them
- `edge`: with no target, the light is on the edge of the display. A target at the edge has its lines inside the display
- `editor`: the ring is white, without a glow
- `settings`: Reduce Motion and Increase Contrast

## How to get to it (user POV)
⇧⌘X, then point at a window, at the menu bar, or drag.

## Driving it with verify
Preconditions: none beyond the doctor. `verify run windows` checks the colour at the round corners. The rest is for looking at, and not part of a plain `verify run`:
- `_look`: pictures of every state, on a light and on a dark desktop
- `_look-contrast`: the same with Increase Contrast
- `_look-entrance`: films the entrance, without and with Reduce Motion, and over a square and a very round window. Step through the corners: the ring and the dark line have the same ones in every picture. macOS gives up to 60 pictures a second

`EntranceTests` checks that a move over no window does not cut the entrance short.

## Gotchas
- The windows lie below the cover, so that no picture has the menu bar or the Dock. The still does not show them, and a window appears once its own picture has come.
- The pictures leave out the last 60 pt at the right, where macOS shows its recording dot.
- Two displays cannot be tried here. `LightTests` has the rules for them.
