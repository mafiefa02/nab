# Mark up and copy

Text, arrow, box and blur on the picture, in place. Only this part of Cuplik writes to the clipboard.

## Sub-features
- `marks`: each tool, all colours, on light and dark content
- `same`: the copy equals the screen, marks included
- `typing`: new lines, accents, editing and moving text
- `history`: undo and redo
- `keep`: with marks, a drag outside, ⇧⌘X and right click do nothing, and Escape in a drag drops only that drag
- `private`: two pictures that differ only under a blur give the same copy
- `failed`: when the clipboard refuses the picture, the editor comes back with its marks
- `toolbar`: opaque, and on screen at the bottom edge, corner, tiny and full-screen sizes

## How to get to it (user POV)
Pick anything. Tools are in the toolbar, or keys 1 to 4 and C.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run editor`: all lines PASS. Look at `editor-marks-light.png`, `editor-marks-dark.png` and the `toolbar-` pictures.

## Gotchas
- Tool and colour are remembered between captures, so choose the tool before you click.
- `private` is tested more widely by the unit tests (`make test`): see-through content, overlapping blurs, 1x.
- The toolbar's shadow falls on the last points of the picture on screen. Leave those out when you compare the screen with a copy.
- `failed` works by pausing our own Cuplik in the middle of its write and clearing the clipboard.
- The toolbar positions are judged by looking at the pictures. Their exact numbers are in the unit tests.
