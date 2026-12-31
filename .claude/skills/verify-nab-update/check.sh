#!/bin/bash
# Checks the update model, then proves that each guard matters by removing it.
set -euo pipefail
cd "$(dirname "$0")"
repo=$(git rev-parse --show-toplevel)
session=../verify-nab-session
version=1.7.4
jar=$session/.tools/tla2tools-$version.jar
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

if [ ! -f "$jar" ]; then
  mkdir -p "$session/.tools"
  curl -fsSL -o "$jar.part" "https://github.com/tlaplus/tlaplus/releases/download/v$version/tla2tools.jar"
  mv "$jar.part" "$jar"
fi
echo "$(cat $session/tla2tools.sha256)  $jar" | shasum -a 256 -c - >/dev/null || { echo "tla2tools.jar does not match its checksum"; exit 1; }

status=0
synced=$(cat synced-commit)
if ! git -C "$repo" diff --quiet "$synced" -- Sources/Nab/Updater.swift Sources/Nab/AppDelegate.swift; then
  echo "OUT OF DATE  covered code changed since $synced. Compare it with the model before trusting a pass."
  status=2
fi

run() { # name, expected ("pass" or the property that must break), two switches, the property to check (default: all)
  mkdir -p "$work/$1.tmp"
  cat > "$work/$1.cfg" <<CFG
SPECIFICATION Spec
CONSTANTS
  MaxUpdates = 3
  LooksBeforeReply = $3
  RefusalKeepsUpdate = $4
PROPERTIES ${5:-CaptureIsKept WindowIsKept UserMayQuit UpdateArrives}
CHECK_DEADLOCK FALSE
CFG
  local out="$work/$1.out" code=0
  java -XX:+UseParallelGC -Xmx512m -Djava.io.tmpdir="$work/$1.tmp" -cp "$jar" tlc2.TLC -workers 2 -metadir "$work/$1" \
    -config "$work/$1.cfg" UpdateRestart.tla > "$out" 2>&1 || code=$?
  if [ "$2" = pass ]; then
    if [ $code = 0 ]; then echo "PASS   $1  ($(grep -E 'distinct states found' "$out" | tail -1))"
    else echo "FAIL   $1"; grep -v '^$' "$out" | tail -80; status=1; fi
  elif [ $code != 0 ] && grep -qE 'is violated|were violated' "$out"; then echo "CAUGHT $1  breaks: $2"
  else echo "MISSED $1  expected: $2"; tail -20 "$out"; status=1; fi
}
# Each broken variant is checked against only the property it must break.
run current-code           pass          TRUE  TRUE
run no-look-before-reply   CaptureIsKept FALSE TRUE  CaptureIsKept
run no-look-at-windows     WindowIsKept  FALSE TRUE  WindowIsKept
run refusal-drops-update   UpdateArrives TRUE  FALSE UpdateArrives
exit $status
