---
name: verify-nab-session
description: Formally checks Nab's capture session (freeze, pick, capture window, edit, copy, cancel) with a small TLA+ model. Use before merging any change to CaptureController.swift, to how Stage.swift or Editor.swift start, cancel, reselect or copy, or to the queue of window captures in ScreenFreezer.swift.
---

# Verify the capture session

Captures finish at unpredictable moments. The user can press Escape or ⇧⌘X while one is still running. Tests rarely hit those orders, so a model checker tries all of them.

## What must always hold

| Property | In plain words | Harm if it breaks |
| --- | --- | --- |
| `NoStrayOverlay` | The frozen picture is on screen only while a session owns it. | The Mac looks frozen and nothing closes it. |
| `NoCaptureAfterEnd` | Windows are captured only for the session that is open. | Captures nobody wants hold up the next shortcut. |
| `OnlyCurrentTaskIsLive` | A cancelled capture can no longer change anything. | An old capture takes over a new one. |
| `CopyOnly` | The clipboard changes once per Copy and never otherwise. | The user loses what they had copied. |
| `SavedOnlyByCopy` | A picture is saved once per Copy that worked, never after a cancel or a failed copy. | The history shows a picture the user threw away. |
| `WorkIsKept` | Marks go away only by Copy, cancel or Undo. | Edits are lost by accident. |
| `NeverStuck` | A capture in progress always ends. | The shortcut stops working. |

## Run

```
.claude/skills/verify-nab-session/check.sh
```

It takes about a minute, two checks at a time, and needs Java 11 or later. The first run downloads TLC 1.7.4 and checks its checksum. Expect one `PASS` and eight `CAUGHT`. Each `CAUGHT` line removes one safeguard from the model and shows that the check notices.

- `FAIL` prints the shortest sequence of steps that breaks a property. Read it with the pstack `/statechart` skill. `event` names each step. Follow the same steps in the code. If the code cannot take them, the model is wrong. If it can, it is a real bug.
- `MISSED` means a property no longer notices a missing safeguard. Fix the model.
- `OUT OF DATE` means covered code changed after the commit in `synced-commit`. The result says nothing about the new code until you compare the two.

## What the model covers

| Model | Code |
| --- | --- |
| `HotKeyStart`, `HotKeyCancel` | `CaptureController.toggle`, `freeze` |
| `Cancel` | `end` through Escape, right click, `screensChanged` when a display in use changed |
| `ResumeAccess`, `ResumeFreeze`, `ResumeError`, `ResumeStale` | the task body in `freeze`: first the permission check, then the capture |
| `PickWindow`, `ResumeWindow` | `capture` |
| `QueueDone`, and `queues` in `ResumeFreeze` and `End` | `WindowPictures`, which `Stage` starts and cancels |
| `PickArea` | `edit` |
| `Copy`, `CopyFails`, `AlertCloses` | `copy` |
| `Reselect`, `AddMark`, `Undo` | `onReselect`, `Editor.press(at:)`, `History` |

One step in the model is the code between two `await`s, because all of it runs on the main actor.

## After a change

1. Read the diff of the four covered files since `synced-commit`.
2. Change the model to match the code. Never loosen a property to make it pass.
3. If you add a safeguard, add a switch for it and a `run` line that turns it off.
4. Run `check.sh`. When the model describes the code again, write the new commit hash to `synced-commit`.

## Limits

Up to 5 captures and 2 marks per run. It assumes that macOS always answers a capture request, and that a closed overlay receives no more keys. It checks when a picture is handed to `Shelf`, not what `Shelf` then does with it. `ShelfTests` covers that. It knows that the windows' pictures are still being taken, not which one is next: `FreezingTests` covers that. It does not cover pictures, drawing, text typing, the pointer, what `ScreenAccess` answers, or alerts. `OnboardingTests` tries every order of onboarding steps on the real code. Unit tests and `verify-nab` cover some of those.
