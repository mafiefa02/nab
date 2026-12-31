# Keyboard only

Arrow keys move the real pointer and Space is its button, both when picking and in the editor.

## Sub-features
- `move`: 1 pt, 50 pt with ⇧, faster while held, diagonal
- `press`: Space holds and lets go, Escape drops only that drag
- `whole-job`: pick an area, draw a box, type, move the text, copy
- `first-space`: after Return finishes an area, or Space presses a button, the next Space works (the button case is in `editor`)
- `buttons`: Space presses a toolbar button, hovering shows its hint

## How to get to it (user POV)
⇧⌘X, then use the arrow keys and Space.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run keyboard`: all lines PASS. Look at `keyboard-editor.png` and `toolbar-hint.png`.

## Gotchas
- With the Text tool one Space starts typing. The next Space is a letter.
- `type` sends letters without real key codes, so a space in it does not act as the Space key.
