#!/bin/bash
# Checks the two models, then proves that each guard matters by removing it.
set -euo pipefail
cd "$(dirname "$0")"
repo=$(git rev-parse --show-toplevel)
version=1.7.4
jar=.tools/tla2tools-$version.jar
sum=$(cat tla2tools.sha256)
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

if [ ! -f "$jar" ]; then
  mkdir -p .tools
  curl -fsSL -o "$jar.part" "https://github.com/tlaplus/tlaplus/releases/download/v$version/tla2tools.jar"
  mv "$jar.part" "$jar"
fi
echo "$sum  $jar" | shasum -a 256 -c - >/dev/null || { echo "tla2tools.jar does not match its checksum"; exit 1; }

status=0
synced=$(cat synced-commit)
if ! git -C "$repo" diff --quiet "$synced" -- Sources/Nab/CaptureController.swift Sources/Nab/Stage.swift Sources/Nab/Editor.swift Sources/Nab/ScreenFreezer.swift; then
  echo "OUT OF DATE  covered code changed since $synced. Compare it with the model before trusting a pass."
  status=2
fi

workers=$(( ($(sysctl -n hw.ncpu 2>/dev/null || nproc) + 1) / 2 ))
run() { # name, expected ("pass" or the property that must break), eight switches
  cat > "$work/$1.cfg" <<CFG
SPECIFICATION Spec
CONSTANTS
  MaxTasks = 5
  MaxMarks = 2
  ChecksCancelled = $3
  EndCancelsTask = $4
  HotKeyKeepsEdit = $5
  ReselectNeedsNoMarks = $6
  FailedCopyKeepsEdit = $7
  RechecksAfterAlert = $8
  SavesAfterWrite = $9
  CloseStopsQueue = ${10}
INVARIANTS NoCaptureAfterEnd NoStrayOverlay OnlyCurrentTaskIsLive CopyOnly SavedOnlyByCopy
PROPERTIES WorkIsKept NeverStuck
CHECK_DEADLOCK FALSE
CFG
  check CaptureSession "$1" "$2"
}
run_queue() { # name, expected, requests for each window, three switches
  cat > "$work/$1.cfg" <<CFG
SPECIFICATION Spec
CONSTANTS
  Count = 4
  Callers = {a, b, c}
  AtOnce = 2
  Requests = $3
  CancelEmptiesQueue = $4
  CancelAnswersCallers = $5
  KnowsItsWindows = $6
INVARIANTS NoRequestAfterCancel FewAtOnce WantedFirst
PROPERTIES EveryCallerIsAnswered
CHECK_DEADLOCK FALSE
CFG
  check WindowQueue "$1" "$2"
}
check() { # model, name, expected
  set -- "$2" "$3" "$1"
  local out="$work/$1.out" code=0
  # TLC unpacks its own modules into the temporary folder and deletes them at the end, so runs must not share it.
  mkdir -p "$work/$1.tmp"
  java -XX:+UseParallelGC -Xmx1g -Djava.io.tmpdir="$work/$1.tmp" -cp "$jar" tlc2.TLC -workers "$workers" -metadir "$work/$1" \
    -config "$work/$1.cfg" "$3.tla" > "$out" 2>&1 || code=$?
  if [ "$2" = pass ]; then
    if [ $code = 0 ]; then echo "PASS   $1  ($(grep -E 'distinct states found' "$out" | tail -1))"
    else echo "FAIL   $1"; grep -v '^$' "$out" | tail -80; touch "$work/failed"; fi
  elif grep -q "$2" "$out" && [ $code != 0 ]; then echo "CAUGHT $1  breaks: $2"
  else echo "MISSED $1  expected: $2"; tail -20 "$out"; touch "$work/failed"; fi
}
# Two at a time: each one may take 1 GB. The first is by far the longest, so the others share the second place.
run current-code          pass                                   TRUE TRUE TRUE TRUE TRUE TRUE TRUE TRUE > "$work/first" &
{
  run no-cancelled-check    "is violated"                          FALSE TRUE TRUE TRUE TRUE TRUE TRUE TRUE
  run end-does-not-cancel   "is violated"                          TRUE FALSE TRUE TRUE TRUE TRUE TRUE TRUE
  run hotkey-drops-edit     "WorkIsKept"                           TRUE TRUE FALSE TRUE TRUE TRUE TRUE TRUE
  run drag-drops-edit       "WorkIsKept"                           TRUE TRUE TRUE FALSE TRUE TRUE TRUE TRUE
  run failed-copy-ends      "WorkIsKept"                           TRUE TRUE TRUE TRUE FALSE TRUE TRUE TRUE
  run no-check-after-alert  "NoStrayOverlay is violated"           TRUE TRUE TRUE TRUE TRUE FALSE TRUE TRUE
  run saves-before-write    "SavedOnlyByCopy is violated"         TRUE TRUE TRUE TRUE TRUE TRUE FALSE TRUE
  run close-keeps-queue     "NoCaptureAfterEnd is violated"      TRUE TRUE TRUE TRUE TRUE TRUE TRUE FALSE
  run_queue current-queue      pass                                 1 TRUE TRUE TRUE
  run_queue asks-twice         "NoRequestAfterCancel is violated"   2 TRUE TRUE TRUE
  run_queue cancel-keeps-rest  "NoRequestAfterCancel is violated"   1 FALSE TRUE TRUE
  run_queue cancel-tells-nobody "Temporal properties were violated" 1 TRUE FALSE TRUE
  run_queue waits-for-stranger "Temporal properties were violated"  1 TRUE TRUE FALSE
} > "$work/others" &
wait
cat "$work/first" "$work/others"
[ ! -e "$work/failed" ] || status=1
exit $status
