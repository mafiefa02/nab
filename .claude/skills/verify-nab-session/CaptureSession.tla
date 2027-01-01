--------------------------- MODULE CaptureSession ---------------------------
(* Models Sources/Nab/CaptureController.swift and the input paths of      *)
(* Stage.swift. All of that code runs on the main actor, so everything       *)
(* between two awaits is one step here. A capture finishes in two steps:     *)
(* the system answers (Answer), then the task resumes on the main actor      *)
(* (Resume...). Anything the user does can land between them.                *)
EXTENDS Naturals, FiniteSets

CONSTANTS
  MaxTasks,        \* captures started in one run
  MaxMarks,        \* marks added in one editor
  ChecksCancelled, \* TRUE in the code: guard !Task.isCancelled after each await
  EndCancelsTask,  \* TRUE in the code: end() calls task.cancel()
  HotKeyKeepsEdit, \* TRUE in the code: toggle() leaves .editing alone
  ReselectNeedsNoMarks, \* TRUE in the code: Editor.press(at:) checks history.marks
  FailedCopyKeepsEdit,  \* TRUE in the code: copy() calls end() only after the write
  SavesAfterWrite,      \* TRUE in the code: copy() calls onCopied(png) only after the write
  CloseStopsQueue,      \* TRUE in the code: Stage.close() calls windows.cancel()
  RechecksAfterAlert    \* TRUE in the code: guard case .editing = session after the alert

VARIABLES
  session,   \* idle, freezing, selecting, capturingWindow, editing
  current,   \* the task the session holds, or 0
  tasks,     \* id -> [kind, answer, cancelled]
  overlays,  \* stages on screen, named by the freeze task that made them
  stage,     \* the stage the session holds, or 0
  queues,    \* stages whose windows are still being captured one after the other
  marks,     \* marks in the editor
  writes,    \* clipboard writes
  copies,    \* times the user pressed Copy
  saves,     \* pictures handed to the history
  alert,     \* the "could not copy" alert is up and the overlays are hidden
  event      \* last step, for reading traces and for WorkIsKept

vars == <<session, current, tasks, overlays, stage, queues, marks, writes, copies, saves, alert, event>>

Ids == 1..MaxTasks
Started == DOMAIN tasks
Next1 == Cardinality(Started) + 1
Drop(f, k) == [i \in DOMAIN f |-> IF i = k THEN [f[i] EXCEPT !.answer = "over"] ELSE f[i]]
Add(kind) == [i \in Started \cup {Next1} |->
  IF i = Next1 THEN [kind |-> kind, answer |-> "none", cancelled |-> FALSE] ELSE tasks[i]]

Init ==
  /\ session = "idle" /\ current = 0 /\ stage = 0 /\ marks = 0
  /\ tasks = <<>> /\ overlays = {} /\ queues = {} /\ writes = 0 /\ copies = 0 /\ saves = 0 /\ alert = 0 /\ event = "launch"

(* end(): cancel the task if there is one, close the stage with its queue, go idle. Whoever waits for *)
(* a window gets nothing then. That is an Answer to a task that is already cancelled.                 *)
(* WindowQueue.tla has what the queue does in between, and that every caller gets an answer.          *)
End(t) ==
  /\ session' = "idle" /\ current' = 0 /\ stage' = 0 /\ marks' = 0
  /\ overlays' = overlays \ {stage}
  /\ queues' = IF CloseStopsQueue THEN queues \ {stage} ELSE queues
  /\ tasks' = IF current # 0 /\ EndCancelsTask
              THEN [t EXCEPT ![current].cancelled = TRUE] ELSE t

HotKeyStart ==
  /\ alert = 0 \* guard NSApp.modalWindow == nil
  /\ session = "idle" /\ Next1 \in Ids
  /\ tasks' = Add("access") /\ current' = Next1 /\ session' = "freezing"
  /\ event' = "hotkey"
  /\ UNCHANGED <<overlays, stage, queues, marks, writes, copies, saves, alert>>

HotKeyCancel ==
  /\ alert = 0
  /\ session \in {"selecting", "capturingWindow"} \cup (IF HotKeyKeepsEdit THEN {} ELSE {"editing"})
  /\ End(tasks) /\ event' = "hotkey" /\ UNCHANGED <<writes, copies, saves, alert>>

(* Escape, a right click where it cancels, or a display in use that changed.  *)
(* Only the display change can happen while the alert is up.                  *)
Cancel ==
  /\ session # "idle"
  /\ End(tasks) /\ event' = "cancel" /\ UNCHANGED <<writes, copies, saves, alert>>

(* The permission check or ScreenCaptureKit answers. This happens off the main actor, at any time. *)
(* For a window, an error is no picture: it is covered and macOS could not capture it.             *)
Answer(t) ==
  /\ tasks[t].answer = "none"
  /\ \E a \in {"ok", "error"}: tasks' = [tasks EXCEPT ![t].answer = a]
  /\ event' = "answer"
  /\ UNCHANGED <<session, current, overlays, stage, queues, marks, writes, copies, saves, alert>>

Stale(t) == ChecksCancelled /\ tasks[t].cancelled

ResumeStale(t) ==
  /\ tasks[t].answer \in {"ok", "error"} /\ Stale(t)
  /\ tasks' = Drop(tasks, t) /\ event' = "resume"
  /\ UNCHANGED <<session, current, overlays, stage, queues, marks, writes, copies, saves, alert>>

(* Nab may record the screen, so the same task goes on to capture it. *)
ResumeAccess(t) ==
  /\ tasks[t].kind = "access" /\ tasks[t].answer = "ok" /\ ~Stale(t)
  /\ tasks' = [tasks EXCEPT ![t].kind = "freeze", ![t].answer = "none"] /\ event' = "resume"
  /\ UNCHANGED <<session, current, overlays, stage, queues, marks, writes, copies, saves, alert>>

(* freeze() succeeded: a new Stage goes on screen and select() begins. The stage starts the queue *)
(* of window captures. None are asked for before, so a cancelled freeze leaves no queue behind.    *)
ResumeFreeze(t) ==
  /\ tasks[t].kind = "freeze" /\ tasks[t].answer = "ok" /\ ~Stale(t)
  /\ overlays' = overlays \cup {t} /\ stage' = t /\ queues' = queues \cup {t}
  /\ session' = "selecting" /\ current' = 0 /\ marks' = 0
  /\ tasks' = Drop(tasks, t) /\ event' = "resume" /\ UNCHANGED <<writes, copies, saves, alert>>

(* No permission, freeze() threw, or no picture of the window: end(), then the onboarding window or an alert. *)
ResumeError(t) ==
  /\ tasks[t].answer = "error" /\ ~Stale(t)
  /\ End(Drop(tasks, t)) /\ event' = "resume" /\ UNCHANGED <<writes, copies, saves, alert>>

(* The picture of the window is there. Often the queue had taken it before the pick. *)
(* The task kept the stage it was started with.                                      *)
ResumeWindow(t) ==
  /\ tasks[t].kind = "window" /\ tasks[t].answer = "ok" /\ ~Stale(t)
  /\ session' = "editing" /\ current' = 0 /\ stage' = tasks[t].stage /\ marks' = 0
  /\ tasks' = Drop(tasks, t) /\ event' = "resume"
  /\ UNCHANGED <<overlays, queues, writes, copies, saves, alert>>

(* The last window's own picture is there, so nothing more is asked of macOS. *)
QueueDone(s) ==
  /\ queues' = queues \ {s} /\ event' = "drained"
  /\ UNCHANGED <<session, current, tasks, overlays, stage, marks, writes, copies, saves, alert>>

PickArea ==
  /\ session = "selecting"
  /\ session' = "editing" /\ marks' = 0 /\ event' = "pick"
  /\ UNCHANGED <<current, tasks, overlays, stage, queues, writes, copies, saves, alert>>

PickWindow ==
  /\ session = "selecting" /\ Next1 \in Ids
  /\ tasks' = [i \in Started \cup {Next1} |->
       IF i = Next1 THEN [kind |-> "window", answer |-> "none", cancelled |-> FALSE, stage |-> stage]
       ELSE tasks[i]]
  /\ current' = Next1 /\ session' = "capturingWindow" /\ event' = "pick"
  /\ UNCHANGED <<overlays, stage, queues, marks, writes, copies, saves, alert>>

AddMark ==
  /\ alert = 0 /\ session = "editing" /\ marks < MaxMarks
  /\ marks' = marks + 1 /\ event' = "mark"
  /\ UNCHANGED <<session, current, tasks, overlays, stage, queues, writes, copies, saves, alert>>

Undo ==
  /\ alert = 0 /\ session = "editing" /\ marks > 0
  /\ marks' = marks - 1 /\ event' = "undo"
  /\ UNCHANGED <<session, current, tasks, overlays, stage, queues, writes, copies, saves, alert>>

(* A drag that starts outside the picture. *)
Reselect ==
  /\ alert = 0 /\ session = "editing" /\ (ReselectNeedsNoMarks => marks = 0)
  /\ session' = "selecting" /\ marks' = 0 /\ event' = "reselect"
  /\ UNCHANGED <<current, tasks, overlays, stage, queues, writes, copies, saves, alert>>

Copy ==
  /\ alert = 0 /\ session = "editing"
  /\ End(tasks) /\ writes' = writes + 1 /\ copies' = copies + 1
  /\ saves' = saves + 1 /\ event' = "copy"
  /\ UNCHANGED alert

(* The write failed. The overlays are hidden and an alert runs, which lets       *)
(* display changes through. `alert` keeps the stage that copy() will show again. *)
CopyFails ==
  /\ session = "editing" /\ alert = 0
  /\ IF FailedCopyKeepsEdit
     THEN /\ overlays' = overlays \ {stage} /\ alert' = stage
          /\ UNCHANGED <<session, current, tasks, stage, queues, marks>>
     ELSE End(tasks) /\ UNCHANGED alert
  /\ saves' = IF SavesAfterWrite THEN saves ELSE saves + 1
  /\ event' = "copyfails" /\ UNCHANGED <<writes, copies>>

AlertCloses ==
  /\ alert # 0 /\ alert' = 0
  /\ overlays' = IF session = "editing" \/ ~RechecksAfterAlert
                 THEN overlays \cup {alert} ELSE overlays
  /\ event' = "alertcloses"
  /\ UNCHANGED <<session, current, tasks, stage, queues, marks, writes, copies, saves>>

Next ==
  \/ HotKeyStart \/ HotKeyCancel \/ Cancel
  \/ PickArea \/ PickWindow \/ AddMark \/ Undo \/ Reselect \/ Copy
  \/ CopyFails \/ AlertCloses
  \/ \E t \in Started:
       Answer(t) \/ ResumeStale(t) \/ ResumeAccess(t) \/ ResumeFreeze(t) \/ ResumeError(t) \/ ResumeWindow(t)
  \/ \E s \in queues: QueueDone(s)

Fair ==
  /\ \A t \in Ids:
       /\ WF_vars(t \in Started /\ Answer(t))
       /\ WF_vars(t \in Started /\ (ResumeStale(t) \/ ResumeAccess(t) \/ ResumeFreeze(t) \/ ResumeError(t) \/ ResumeWindow(t)))

Spec == Init /\ [][Next]_vars /\ Fair

(* The frozen picture is on screen exactly while a session owns it, except behind the alert. *)
NoStrayOverlay ==
  overlays = IF session \in {"selecting", "capturingWindow", "editing"} /\ alert = 0
             THEN {stage} ELSE {}

(* Windows are captured only for the session that is open. What a closed one still asked for would hold up the next. *)
NoCaptureAfterEnd == queues \subseteq (IF session \in {"selecting", "capturingWindow", "editing"} THEN {stage} ELSE {})

(* Only the task that the session holds can still change anything. *)
OnlyCurrentTaskIsLive ==
  \A t \in Started: tasks[t].answer # "over" /\ ~tasks[t].cancelled => t = current

(* The clipboard changes once per Copy and never otherwise. *)
CopyOnly == writes = copies

(* A picture is saved once per Copy that worked, never after a cancel or a failed copy. *)
SavedOnlyByCopy == saves = writes

(* Marks go away only by Copy, by cancelling, or by Undo. *)
WorkIsKept == [][marks > 0 /\ marks' < marks => event' \in {"copy", "cancel", "undo"}]_vars

(* A capture in progress always ends, so the app cannot hang between states. *)
NeverStuck == session \in {"freezing", "capturingWindow"} ~>
              session \in {"idle", "selecting", "editing"}
=============================================================================
