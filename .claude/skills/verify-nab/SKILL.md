---
name: verify-nab
description: Drives the real Nab app (macOS menu bar screenshot tool) with real keys and mouse, and checks the clipboard pixel by pixel. Use after changing anything in Sources/Nab, or when asked to verify, test or screenshot Nab.
---

# Verify Nab

One command builds the app, drives it and cleans up. Paths are relative to the repo root.

```
.claude/skills/verify-nab/verify run                  # all nine scenarios, about two and a half minutes
.claude/skills/verify-nab/verify run editor keyboard  # some of them
.claude/skills/verify-nab/verify --out DIR run        # screenshots go to DIR
```

**It takes over the screen, mouse and keyboard while it runs.** Tell the user before you start. It waits until the Mac has been idle for two seconds, and gives up after two minutes.

## Launch

`run` builds with `make app`, copies the bundle to `~/Library/Caches/nab-verify`, gives the copy the bundle id `com.mafiefa.nab.verify`, and starts its inner binary. The code is the shipped code. The other id keeps tests away from the user's settings and saved screenshots. Started this way, the app inherits the terminal's Screen Recording permission.

Exit codes: 0 all passed, 1 a check failed, 2 refused to run or stopped by an alert of macOS, 130 interrupted.

## Doctor

```
.claude/skills/verify-nab/verify doctor
```

Never touches the clipboard or the screen. It refuses when another Nab or Vorssaint is running, ⇧⌘X is taken, a permission is missing, macOS shows an alert, or there is not exactly one display of at least 1280x800 pt. Do not work around a refusal. Never quit the user's apps for them. Ask.

## Drive

Scenarios are in `harness/Scenarios.swift`, helpers in `harness/Support.swift`. Use the helpers, because they carry the safety rules:

- `open()` presses ⇧⌘X and waits for the overlay. `copied { }` returns the picture an action puts on the clipboard.
- `key`, `type`, `click`, `drag` send real events, and only while the harness is the app in front. If another app comes to the front, the run stops.
- `save` and `saveCopy` are the only ways to write a picture. They refuse if any window that is not ours is in it. Never write a picture another way.

`launchApp(arguments:)` can start Nab with `--reduce-motion` or `--increase-contrast`. Never change these settings of the Mac.

To add a check, extend a scenario and its file in `features/`.

## Alerts of macOS

macOS can ask for a permission at any moment, also in the middle of a run, and a click or Return of the harness could answer it. So a run does not start while an alert is open, and stops when one appears: it looks before every key and click, and ten times a second between them. Do not answer the alert and do not run again until the user has. An alert counts when a process that draws them for macOS owns it, or when it has the level of a modal panel.

After a change to this, `verify run _alert` and `verify run _alert-click` must both print STOPPED. They show an alert of their own that asks for nothing.

## Evidence

Screenshots land in `.build/verify/shots`, or in `--out`. `make clean` deletes the default folder. The printed PASS and FAIL lines are the main proof: each copy is compared with what was on screen. Look at the screenshots too, because a check cannot tell whether something looks right.

A line saying a picture was "not saved" counts as a failure. The line names the window that was in the way. If it was something passing, such as a notification, run that scenario again.

## Cleanup

The run saves the whole clipboard to a file before it touches it. It puts it back after success, failure, Ctrl-C, TERM, HUP or a crash, then checks that it matches. It stops only the Nab it started.

```
.claude/skills/verify-nab/verify prove-restore  # ends runs in six ways and compares the clipboard
.claude/skills/verify-nab/verify recover        # if everything was killed at once and the backup is still there
.claude/skills/verify-nab/verify clean          # deletes the cache folder, keeps the screenshots
```

Run `prove-restore` after changing `verify`, `Clipboard.swift` or `finish` in `main.swift`.

## Not covered

- The permission steps of onboarding and what macOS asks there. The app borrows the terminal's permission, so it never needs its own
- Launch at Login, and the app started from Finder or `/Applications`
- More than one display, full-screen apps, other Spaces
- Input methods such as Japanese. Only an accent key is tested, on a layout where ⌥E is one
- Another app that takes ⇧⌘X without asking for exclusive use. macOS does not report it, so only Vorssaint is checked by name

A clipboard manager such as Raycast may list the test pictures in its history.

See [features/README.md](features/README.md) for what each scenario proves.
