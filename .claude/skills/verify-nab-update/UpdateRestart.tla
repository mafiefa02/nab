--------------------------- MODULE UpdateRestart ---------------------------
(* Models Sources/Nab/Updater.swift and applicationShouldTerminate in          *)
(* AppDelegate.swift. All of that code runs on the main actor, so everything   *)
(* between two awaits is one step here. Sparkle works in another process:      *)
(* between the call to `install` and the quit it asks for, the user can do     *)
(* anything. The same is true while applicationShouldTerminate waits.          *)
EXTENDS Naturals

CONSTANTS
  MaxUpdates,       \* updates downloaded in one run
  LooksBeforeReply, \* TRUE in the code: the same question again, right before the reply
  RefusalKeepsUpdate \* TRUE in the code: a refused quit goes back to `ready`

VARIABLES
  state,    \* nothing, ready, restarting
  cause,    \* away, asked: why it is restarting
  updates,  \* updates downloaded so far
  called,   \* `install` was called, and Sparkle has not asked for the quit yet. One call, one quit.
  capture,  \* a capture is in progress
  window,   \* a window or an alert is open, or onboarding is unfinished
  present,  \* the user touched the Mac in the last five minutes
  quit,     \* no, or who asked for the quit that is waiting for its reply: update, user
  overruled, \* the user quit, and that quit was refused
  running,
  event     \* last step, for reading traces

vars == <<state, cause, updates, called, capture, window, present, quit, overruled, running, event>>

InUse(c) == capture \/ (c = "away" /\ window)

Init ==
  /\ state = "nothing" /\ cause = "away" /\ updates = 0 /\ called = FALSE
  /\ capture = FALSE /\ window = FALSE /\ present = TRUE
  /\ quit = "no" /\ overruled = FALSE /\ running = TRUE /\ event = "launch"

(* updater(_:willInstallUpdateOnQuit:immediateInstallationBlock:) *)
Downloaded ==
  /\ running /\ state = "nothing" /\ updates < MaxUpdates
  /\ state' = "ready" /\ updates' = updates + 1 /\ event' = "downloaded"
  /\ UNCHANGED <<overruled, cause, called, capture, window, present, quit, running>>

(* The task that looks once a minute while an update is ready. *)
AwayCheck ==
  /\ running /\ state = "ready" /\ ~present
  /\ ~InUse("away")
  /\ state' = "restarting" /\ cause' = "away" /\ called' = TRUE /\ event' = "awaycheck"
  /\ UNCHANGED <<overruled, updates, capture, window, present, quit, running>>

(* Restart to Update in a menu. It works again while a restart is under way, in case that one got lost. *)
Asked ==
  /\ running /\ state \in {"ready", "restarting"}
  /\ state' = "restarting" /\ cause' = "asked" /\ called' = TRUE /\ present' = TRUE /\ event' = "asked"
  /\ UNCHANGED <<overruled, updates, capture, window, quit, running>>

(* Sparkle asks Nab to quit, and applicationShouldTerminate starts to wait. *)
SparkleQuits ==
  /\ running /\ called /\ quit = "no"
  /\ called' = FALSE /\ quit' = "update" /\ event' = "sparklequits"
  /\ UNCHANGED <<overruled, state, cause, updates, capture, window, present, running>>

UserQuits ==
  /\ running /\ quit = "no"
  /\ quit' = "user" /\ present' = TRUE /\ event' = "userquits"
  /\ UNCHANGED <<overruled, called, state, cause, updates, capture, window, running>>

Refuses == LooksBeforeReply /\
  (capture \/ (state = "restarting" /\ cause = "away" /\ window))

(* The last question and the reply, with no await between them. Nab also asks when the quit    *)
(* arrives. A refusal there is this same step, only sooner.                                     *)
Reply ==
  /\ running /\ quit # "no" /\ quit' = "no" /\ event' = "reply"
  /\ IF Refuses
     THEN /\ state' = IF state = "restarting" /\ RefusalKeepsUpdate THEN "ready" ELSE state
          /\ overruled' = (overruled \/ quit = "user") /\ UNCHANGED running
     ELSE running' = FALSE /\ UNCHANGED <<state, overruled>>
  /\ UNCHANGED <<called, cause, updates, capture, window, present>>

(* Sparkle gave up, for example because the installer failed. *)
Aborted ==
  /\ running /\ state = "restarting" /\ called /\ updates < MaxUpdates
  /\ state' = "nothing" /\ called' = FALSE /\ event' = "aborted"
  /\ UNCHANGED <<overruled, cause, updates, capture, window, present, quit, running>>

StartCapture ==
  /\ running /\ ~capture /\ capture' = TRUE /\ present' = TRUE /\ event' = "startcapture"
  /\ UNCHANGED <<overruled, called, state, cause, updates, window, quit, running>>
EndCapture ==
  /\ running /\ capture /\ capture' = FALSE /\ present' = TRUE /\ event' = "endcapture"
  /\ UNCHANGED <<overruled, called, state, cause, updates, window, quit, running>>
OpenWindow ==
  /\ running /\ ~window /\ window' = TRUE /\ present' = TRUE /\ event' = "openwindow"
  /\ UNCHANGED <<overruled, called, state, cause, updates, capture, quit, running>>
CloseWindow ==
  /\ running /\ window /\ window' = FALSE /\ present' = TRUE /\ event' = "closewindow"
  /\ UNCHANGED <<overruled, called, state, cause, updates, capture, quit, running>>
(* Five minutes without input. A restart that is under way is over long before that. *)
Leave ==
  /\ running /\ quit = "no" /\ ~called /\ present /\ present' = FALSE /\ event' = "leave"
  /\ UNCHANGED <<overruled, called, state, cause, updates, capture, window, quit, running>>

Next ==
  \/ Downloaded \/ AwayCheck \/ Asked \/ SparkleQuits \/ UserQuits \/ Reply \/ Aborted
  \/ StartCapture \/ EndCapture \/ OpenWindow \/ CloseWindow \/ Leave

Spec == Init /\ [][Next]_vars
  /\ WF_vars(Downloaded) /\ WF_vars(AwayCheck) /\ WF_vars(SparkleQuits) /\ WF_vars(Reply)

QuitByUpdate == running /\ ~running' /\ quit = "update"

(* No quit ends a capture in progress, and so no update does. *)
CaptureIsKept == [][running /\ ~running' => ~capture]_vars

(* An update closes an open window only when the user asked for a restart, or to quit. *)
WindowIsKept == [][QuitByUpdate /\ cause = "away" /\ ~overruled => ~window]_vars

(* With no restart under way, only a capture can hold off a quit by the user. *)
UserMayQuit == [][quit = "user" /\ event' = "reply" /\ state # "restarting" /\ ~capture => ~running']_vars

(* Once the user stays away with nothing open, an update that is ready gets installed. *)
UpdateArrives ==
  (state = "ready" /\ <>[](~present /\ ~capture /\ ~window)) ~> (~running \/ state = "nothing")
=============================================================================
