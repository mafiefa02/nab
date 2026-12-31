# Settings

Three settings: the capture shortcut, how long screenshots are kept, and launch at login.

## Sub-features
- `shortcut`: new keys work at once and after closing, the old ones stop
- `keep`: "Don't keep" asks first, deletes what was saved, and later copies are not saved
- `dock`: the Dock icon stays until the last of two windows closes

## How to get to it (user POV)
⌘, in any window of Nab, or Settings in either of its menus.

## Driving it with verify
Preconditions: none beyond the doctor.
- `verify run settings`: all lines PASS. Look at `settings-window.png`, `settings-delete.png` and `history-not-kept.png`.

## Gotchas
- Launch at login is never touched. Turning it on would change the user's Mac.
- The run changes only the settings of `com.mafiefa.nab.verify`.
