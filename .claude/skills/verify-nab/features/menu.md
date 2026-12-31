# Menu bar item

A menu with Capture, Screenshots, Settings, Getting Started and Quit. The icon turns into a tick after copying.

## Sub-features
- `taken`: a note when another app holds ⇧⌘X
- `freed`: opening the menu claims the shortcut again and drops the note
- `capture`: the menu item opens the overlay
- `tick`: the icon changes for about a second

## How to get to it (user POV)
Click the dashed rectangle in the menu bar. It is there unless "Show in menu bar" is off in Settings, which the `settings` scenario covers.

## Driving it with verify
Preconditions: none beyond the doctor. The harness takes ⇧⌘X itself before it starts Nab.
- `verify run menu`: all lines PASS. It saves no pictures, because the menu bar is the user's.

## Gotchas
- The note only appears when the other app asked for exclusive use. Otherwise both apps react.
- If the menu bar has no room for the icon, the `tick` check prints SKIPPED. Report it as not run.
- Launch at login is in the settings window. No scenario touches it.
