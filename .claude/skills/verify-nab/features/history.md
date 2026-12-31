# Past screenshots

A window with every picture that was copied, newest first. Each is saved exactly as it went to the clipboard.

## Sub-features
- `saved`: a copy is saved byte for byte, blur included, and a cancelled capture is not
- `large`: Space shows the selected picture large, Escape goes back
- `again`: Return copies a past picture, closes the window and brings the last app to the front
- `delete`: the file goes when the window closes, unless ⌘Z came first

## How to get to it (user POV)
Choose Screenshots in the menu, or open Nab again.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run history`: all lines PASS. Look at `history-window.png` and `history-large.png`.

## Gotchas
- Nab is the app in front while its window is open. Set `nabMayBeInFront` for that part only.
- The pictures live in `~/Library/Application Support/com.mafiefa.nab.verify`. `verify` deletes that folder before and after a run.
- Age and size limits, a full disk and crashes are in `ShelfTests` (`make test`).
