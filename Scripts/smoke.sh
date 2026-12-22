#!/bin/bash
# Runs the built app with a rule for each case and checks the power assertions
# that macOS reports for it, so rules, timer and assertions are all the real ones.
# Usage: smoke.sh <path to .app> <screenshot directory>
set -euo pipefail
app=$1 shots=$2
mkdir -p "$shots"
binary="$app/Contents/MacOS/Neo Coffee Buzz"
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true' EXIT

held() { pmset -g assertions | grep -c "pid $pid(.*PreventUserIdle$1Sleep" || true; }

start() { # the rule's JSON, without its id
  local hex
  hex=$(printf '[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF",%s}]' "$1" | xxd -p | tr -d '\n')
  "$binary" -hasOnboarded YES -interface both -rules "<$hex>" &
  pid=$!
  sleep 2
}

expect() { # name, wanted number of system and display assertions
  local got
  for _ in {1..40}; do
    got="$(held System) $(held Display)"
    [ "$got" = "$2 $3" ] && break
    sleep 0.5
  done
  screencapture -x "$shots/$1.png" || true
  echo "$1: system and display assertions: $got, expected $2 $3"
  kill -0 "$pid" || { echo "the app has crashed"; exit 1; }
  [ "$got" = "$2 $3" ]
}

stop() {
  kill "$pid"; wait "$pid" 2>/dev/null || true
  [ "$(held System) $(held Display)" = "0 0" ] || { echo "assertions outlived the app"; exit 1; }
  pid=
}

sw_vers
lipo -archs "$binary"

# conditions, target, delay, ending
rule() { printf '"conditions":[%s],"target":"%s","delay":%s,"ending":{"%s":{}}' "$@"; }

for mode in "off 0 0" "doze 1 0" "buzz 1 1"; do
  read -r name system display <<<"$mode"
  start "$(rule "" "$name" 0 keep)"
  expect "$name" "$system" "$display"; stop
done

start "$(rule "" buzz 8 keep)"
expect timer-running 0 0
expect timer-completed 1 1; stop

start "$(rule '{"app":{"_0":{"bundleID":"com.apple.calculator","name":"Calculator"},"_1":"running"}}' buzz 0 restore)"
expect app-not-open 0 0
open -a Calculator
expect app-opened 1 1
killall Calculator
expect app-quit 0 0; stop

start "$(rule '{"network":{"_0":"online"}},{"display":{"_0":"connected"}}' doze 0 restore)"
expect online 1 0
if [ -n "${CI:-}" ]; then # as this turns the network off for a moment
  device=$(route -n get default | awk '/interface/ { print $2 }')
  service=$(networksetup -listnetworkserviceorder | grep -B1 "Device: $device)" | head -1 | sed 's/^([0-9]*) //')
  (sleep 40; sudo networksetup -setnetworkserviceenabled "$service" on) & # whatever happens here
  sudo networksetup -setnetworkserviceenabled "$service" off
  expect offline 0 0
  sudo networksetup -setnetworkserviceenabled "$service" on
  expect online-again 1 0
fi
stop
