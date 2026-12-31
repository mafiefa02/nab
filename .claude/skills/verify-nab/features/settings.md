# Settings

Four settings: the capture shortcut, how long screenshots are kept, whether Nab shows in the menu bar, and launch at login.

## Sub-features
- `shortcut`: new keys work at once and after closing, the old ones stop
- `keep`: "Don't keep" asks first, deletes what was saved, and later copies are not saved
- `menu-bar`: turning the switch off removes the menu bar item, also after a relaunch, and turning it on brings it back
- `dock`: the Dock icon stays until the last of two windows closes

## How to get to it (user POV)
⌘, in any window of Nab, or Settings in either of its menus. Without the menu bar icon, open Nab again and press ⌘,.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run settings`: all lines PASS. Look at `settings-window.png`, `settings-delete.png`, `settings-no-menu-bar.png` and `history-not-kept.png`.

## Gotchas
- Launch at login is never touched. Turning it on would change the user's Mac. It is one row below "Show in menu bar", so check the arrow key counts when a row is added.
- That the icon does not flash at launch is not checked.
- The run changes only the settings of `com.mafiefa.nab.verify`.
