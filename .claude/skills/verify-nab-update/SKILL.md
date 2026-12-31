---
name: verify-nab-update
description: Checks that Nab updates itself safely, with a real copy that updates from a local feed and a small TLA+ model of when it may restart. Use before merging a change to Updater.swift, to how AppDelegate.swift quits, to the Sparkle version, or to how the Makefile packs and signs the app.
---

# Verify that Nab updates itself

Nab downloads a new version without a question and restarts when nobody uses it. A mistake here either throws away someone's work or leaves every installed copy on an old version. Run both checks.

## 1. Update a real copy

```
.claude/skills/verify-nab-update/verify-update                 # about a minute and a half
.claude/skills/verify-nab-update/verify-update restart quit    # some of the scenarios
.claude/skills/verify-nab-update/verify-update away            # hands off the Mac for five minutes
```

It builds the app with `make app`, makes an old and a new copy with the bundle id `com.mafiefa.nab.verify`, signs the new one with a throwaway key, and serves it on `localhost:8766`. Your own Nab, its settings and its screenshots stay as they are. Nab's menu opens a few times, and the `capture` scenario freezes the screen for about three seconds. It never moves the mouse or writes to the clipboard. The terminal needs Accessibility and Screen Recording.

| Scenario | What it proves |
| --- | --- |
| `restart` | A new version arrives without a question. **Restart to Update** installs and starts it. The signature is valid, the identity is the same, and Nab does not come to the front. |
| `quit` | **Quit Nab** installs a waiting update, and Nab stays closed. |
| `capture` | A quit during a capture is refused. After the capture, it works. |
| `refuse` | A version signed with another key is never offered or installed. |
| `nightly` | Only someone who chose Nightly gets a nightly version. |
| `away` | Nab updates itself after five minutes without input. It is not part of the default run. It says SKIPPED when the Mac was in use the whole time. |

The exit code is 0 when everything passed, 1 when a check failed, and 2 when it could not run. `settings-ready.png` in `.build/verify-update` shows the settings with an update waiting.

## 2. Check every order of steps

```
.claude/skills/verify-nab-update/check.sh
```

Sparkle asks Nab to quit from another process, so the user can start a capture between the decision and the quit. Tests rarely hit that moment. The model checker tries every order, in about five seconds. It needs Java 11 or later.

| Property | In plain words | Harm if it breaks |
| --- | --- | --- |
| `CaptureIsKept` | No quit ends a capture in progress. | Marks that were not copied yet are lost. |
| `WindowIsKept` | An update closes an open window only when the user asked for a restart, or to quit. | A window disappears while someone reads it. |
| `UserMayQuit` | With no restart under way, only a capture holds off a quit by the user. | Nab cannot be quit. |
| `UpdateArrives` | Once the user stays away with nothing open, a waiting update is installed. | Nab stays on an old version. |

Expect one `PASS` and three `CAUGHT`. Each `CAUGHT` line removes one safeguard from the model and shows that the check notices. Read a `FAIL` with the pstack `/statechart` skill, and follow the same steps in the code. If the code cannot take them, the model is wrong. If it can, it is a real bug. `OUT OF DATE` means that covered code changed after the commit in `synced-commit`.

| Model | Code |
| --- | --- |
| `Downloaded` | `Updater.updater(_:willInstallUpdateOnQuit:immediateInstallationBlock:)` |
| `AwayCheck` | the waiting task in `Updater` |
| `Asked` | **Restart to Update** in a menu |
| `SparkleQuits`, `UserQuits`, `Reply` | `AppDelegate.applicationShouldTerminate` |
| `Refuses` | `Updater.mayQuit` |
| `Aborted` | `Updater.updater(_:didFinishUpdateCycleFor:error:)` |

After a change, compare the diff since `synced-commit` with the model, change the model to match the code, and never loosen a property to make it pass. Then write the new commit hash to `synced-commit`.

## Limits

The model covers up to 3 updates in one run. It assumes that Sparkle asks for one quit per call to `install`, and that the quit arrives and gets its reply in less than the five minutes that count as away. It does not cover downloading, signatures or the files on disk. `verify-update` covers those for one update at a time.

Two things are known and stay, because Sparkle has no way to take back what it was told. A version that Nab has already found is installed even if the user then chooses another kind of update. After a restart for an update was refused, the next time the user quits, Nab opens again once.

Nothing here checks GitHub, the release workflow, or whether macOS really keeps the Screen Recording permission after an update. The test copy borrows the terminal's permission.
