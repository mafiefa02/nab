# Past screenshots

A window with every picture that was copied, newest first. Each is saved exactly as it went to the clipboard.

## Sub-features
- `saved`: a copy is saved byte for byte, blur included, and a cancelled capture is not
- `large`: Space shows the selected picture large, Escape goes back
- `again`: Return copies a past picture and closes the window
- `front`: hiding Nab or closing its last window brings the last app to the front
- `dock`: the Dock icon is there while the window is open, minimized or hidden, and goes when it closes
- `reopen`: opening Nab again brings a minimized window back
- `delete`: the file goes when the window closes, unless ⌘Z came first

## How to get to it (user POV)
Choose Screenshots in the menu, or open Nab again while it has no window.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run history`: all lines PASS. Look at `history-window.png`, `history-large.png` and `history-deleted.png`.

## Gotchas
- Nab is the app in front while its window is open. Set `nabMayBeInFront` for that part only.
- The pictures live in `~/Library/Application Support/com.mafiefa.nab.verify`. `verify` deletes that folder before and after a run.
- `reopenNab` stands for Spotlight, the Finder and the Dock. No scenario clicks the Dock, because it is the user's.
- Age and size limits, a full disk and crashes are in `ShelfTests` (`make test`).
