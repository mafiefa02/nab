# Mark up and copy

Text, arrow, box and blur on the picture, in place. Only this part of Nab writes to the clipboard.

## Sub-features
- `marks`: each tool, all colours, on light and dark content
- `outline`: off at first. O or its button sets it for the next mark and a drag under way. While typing, only the button does, because O types its letter. Marks already there keep theirs
- `same`: the copy equals the screen, marks included
- `typing`: new lines, accents, editing and moving text
- `history`: undo and redo
- `keep`: with marks, a drag outside, ⇧⌘X and right click do nothing, and Escape in a drag drops only that drag
- `private`: two pictures that differ only under a blur give the same copy
- `failed`: when the clipboard refuses the picture, the editor comes back with its marks
- `toolbar`: opaque, and on screen at the bottom edge, corner, tiny and full-screen sizes

## How to get to it (user POV)
Pick anything. Tools are in the toolbar, or keys 1 to 4, C and O.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run editor`: all lines PASS. Look at `editor-marks-light.png`, `editor-marks-dark.png`, the `outline-` pictures and the `toolbar-` pictures.

## Gotchas
- Tool, colour and outline are remembered between captures, so choose the tool before you click, and turn the outline off again after a check that turns it on.
- Two buttons are clicked at fixed places, `boxButton` and `outlineButton` in `Scenarios.swift`. Measure them again when the toolbar gets wider.
- `private` is tested more widely by the unit tests (`make test`): see-through content, overlapping blurs, 1x.
- The toolbar's shadow falls on the last points of the picture on screen. Leave those out when you compare the screen with a copy.
- `failed` works by pausing our own Nab in the middle of its write and clearing the clipboard.
- The toolbar positions are judged by looking at the pictures. Their exact numbers are in the unit tests.
