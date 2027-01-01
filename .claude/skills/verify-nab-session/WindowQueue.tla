----------------------------- MODULE WindowQueue -----------------------------
(* Models WindowPictures in Sources/Nab/ScreenFreezer.swift: the windows' own *)
(* pictures, taken one after the other while the stage is open. It runs on    *)
(* the main actor, so everything between two awaits is one step here. macOS   *)
(* answers a request at any time, in any order.                               *)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS
  Count,      \* windows in the queue, 1 is the front one
  Callers,    \* previews and picks that ask for a window, each once
  AtOnce,     \* 2 in the code: captures that run at the same time
  Requests,   \* 1 in the code: requests that the capture of one window makes
  CancelEmptiesQueue,   \* TRUE in the code: waiting = []
  CancelAnswersCallers, \* TRUE in the code: each caller is resumed with nothing
  KnowsItsWindows       \* TRUE in the code: guard callers[window.id] != nil

VARIABLES
  waiting,    \* windows whose turn has not come, next one first
  running,    \* window -> requests its capture has made
  taken,      \* windows whose pictures are there
  wants,      \* caller -> the window it waits for, or 0
  asked,      \* callers that have asked
  state,      \* new, open, cancelled
  late        \* something was asked of macOS after the cancel

vars == <<waiting, running, taken, wants, asked, state, late>>

Windows == 1..Count
Stranger == Count + 1 \* a window that was never added
Pending == {waiting[i] : i \in DOMAIN waiting} \cup DOMAIN running
Without(f, w) == [v \in DOMAIN f \ {w} |-> f[v]]
Smaller(a, b) == IF a < b THEN a ELSE b

Init ==
  /\ waiting = [i \in 1..Count |-> i] /\ running = <<>> /\ taken = {}
  /\ wants = [c \in Callers |-> 0] /\ asked = {} /\ state = "new" /\ late = FALSE

(* takeNext(), n times, with the captures in r still running. *)
TakeNext(n, r) ==
  LET k == Smaller(n, Len(waiting))
      next == {waiting[i] : i \in 1..k}
  IN /\ waiting' = SubSeq(waiting, k + 1, Len(waiting))
     /\ running' = [w \in DOMAIN r \cup next |-> IF w \in next THEN 1 ELSE r[w]]
     /\ late' = (late \/ (state = "cancelled" /\ k > 0))

(* The stage opens. *)
Start ==
  /\ state = "new" /\ state' = "open"
  /\ TakeNext(AtOnce, running) /\ UNCHANGED <<taken, wants, asked>>

(* pictures(of:). Whoever gets an answer at once does not wait at all. *)
Ask(c, w) ==
  /\ state # "new" /\ c \notin asked /\ asked' = asked \cup {c}
  /\ IF w \in taken \/ (KnowsItsWindows /\ (w \notin Pending \/ state = "cancelled"))
     THEN UNCHANGED <<waiting, wants>>
     ELSE /\ wants' = [wants EXCEPT ![c] = w]
          /\ waiting' = IF \E i \in DOMAIN waiting: waiting[i] = w
                        THEN <<w>> \o SelectSeq(waiting, LAMBDA v: v # w) ELSE waiting
  /\ UNCHANGED <<running, taken, state, late>>

(* macOS answers, with a picture or an error, and the capture of the window needs another request. *)
AskAgain(w) ==
  /\ w \in DOMAIN running /\ running[w] < Requests
  /\ running' = [running EXCEPT ![w] = @ + 1] /\ late' = (late \/ state = "cancelled")
  /\ UNCHANGED <<waiting, taken, wants, asked, state>>

(* macOS answers, and that was all. *)
Done(w) ==
  /\ w \in DOMAIN running /\ running[w] = Requests
  /\ taken' = taken \cup {w}
  /\ wants' = [c \in Callers |-> IF wants[c] = w THEN 0 ELSE wants[c]]
  /\ TakeNext(1, Without(running, w)) /\ UNCHANGED <<asked, state>>

(* The stage closes. *)
Cancel ==
  /\ state = "open" /\ state' = "cancelled"
  /\ waiting' = IF CancelEmptiesQueue THEN <<>> ELSE waiting
  /\ wants' = IF CancelAnswersCallers THEN [c \in Callers |-> 0] ELSE wants
  /\ UNCHANGED <<running, taken, asked, late>>

Answer(w) == AskAgain(w) \/ Done(w)

Next ==
  \/ Start \/ Cancel
  \/ \E c \in Callers, w \in Windows \cup {Stranger}: Ask(c, w)
  \/ \E w \in Windows: Answer(w)

Spec == Init /\ [][Next]_vars /\ \A w \in Windows: WF_vars(Answer(w))

(* Nothing is asked of macOS once the session is over. It would hold up the next shortcut. *)
NoRequestAfterCancel == ~late

(* More at once would hold up the next shortcut too, because a request cannot be taken back. *)
FewAtOnce == Cardinality(DOMAIN running) <= AtOnce

(* A window that someone waits for goes before all that nobody does. *)
WantedFirst ==
  \A i, j \in DOMAIN waiting:
    i < j /\ (\E c \in Callers: wants[c] = waiting[j]) => \E c \in Callers: wants[c] = waiting[i]

(* Whoever asks gets an answer, also when the session ends first. *)
EveryCallerIsAnswered == \A c \in Callers: wants[c] # 0 ~> wants[c] = 0
=============================================================================
