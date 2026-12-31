# First launch

A small window leads a new user to the first copied picture. The window is also the thing to capture.

## Sub-features
- `card`: the practice card opens on first launch and can be picked like any window
- `copied`: the copy is the card, whole, and the window stays open to show it
- `once`: after the first copy, a new launch opens no window
- `dock`: the Dock icon is there with the window, and not on that next launch

## How to get to it (user POV)
Open Nab for the first time, or choose Getting Started… in either of its menus.

## Driving it with verify
Preconditions: none beyond the doctor. The scenario starts Nab with `launchApp(.new)`.
- `verify run onboarding`: all lines PASS. Look at `onboarding-card.png` and `onboarding-copied.png`.

## Gotchas
- The permission steps cannot be driven. An app that the harness starts borrows the terminal's Screen Recording permission, so onboarding always starts at the card.
- `launchApp()` saves `onboarding` as `done`, so the other scenarios start without the window.
- Nab comes to the front when its window opens. The scenario takes the front back before it sends any key.
