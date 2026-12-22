#!/bin/bash
# Runs the built app in each mode, through a startup rule, and checks the
# power assertions that macOS reports for it.
# Usage: smoke.sh <path to .app> <screenshot directory>
set -euo pipefail
app=$1 shots=$2
mkdir -p "$shots"
binary="$app/Contents/MacOS/Neo Coffee Buzz"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true' EXIT

check() { # mode, wanted number of system and display assertions
  local rule hex got
  rule='[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"startup","target":"'$1'","delay":0,"appEvent":"opens"}]'
  hex=$(printf %s "$rule" | xxd -p | tr -d '\n')
  "$binary" -hasOnboarded YES -interface both -rules "<$hex>" &
  pid=$!
  for _ in {1..20}; do
    sleep 0.5
    got="$(held System) $(held Display)"
    [ "$got" = "$2 $3" ] && [ "$SECONDS" -gt 2 ] && break
  done
  screencapture -x "$shots/$1.png" || true
  echo "$1: system and display assertions: $got, expected $2 $3"
  kill -0 "$pid" || { echo "the app has crashed"; exit 1; }
  [ "$got" = "$2 $3" ]
  kill "$pid"; wait "$pid" 2>/dev/null || true
  [ "$(held System) $(held Display)" = "0 0" ] || { echo "assertions outlived the app"; exit 1; }
  pid=
}

held() { pmset -g assertions | grep -c "pid $pid(.*PreventUserIdle$1Sleep" || true; }

sw_vers
lipo -archs "$binary"
check off 0 0
check doze 1 0
check buzz 1 1
