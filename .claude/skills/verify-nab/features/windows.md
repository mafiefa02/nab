# Pick a window or the display

The window under the pointer is highlighted. It is captured on its own, with clear corners.

## Sub-features
- `hover`, `click`, `tab`: highlight and pick, also a covered window
- `preview`: the bright part and the light around it have the window's round corners, and a covered window is shown whole
- `race`: racing over windows ends on the right one, without a queue of captures
- `press`: a press with no move before it uses its own place, and a still pointer keeps the Tab choice
- `display`: ⇧Return picks everything, menu bar included
- `sheet`, `edge`, `gone`: a sheet, a window past the edge, a window that closed after the freeze
- `nothing`: over the menu bar nothing is picked

## How to get to it (user POV)
⇧⌘X, then point and click, or Tab and Return. ⇧Return for the display.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run windows`: all lines PASS. Look at `window-hover.png`, `window-tab-to-covered.png`, `window-editor.png`.

## Gotchas
- The window's own picture arrives a moment after the highlight. Wait before you compare.
- The whole-display picture shows the user's menu bar. It is compared in memory and must never be saved.
- A hidden window can still be captured. To test `gone`, destroy it.
- A window that fills the display counts as a full-screen app, so the backdrop is 1 pt narrower.
