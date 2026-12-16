#!/usr/bin/env bash
# Launch a host and a client on this machine (ENet localhost). Ctrl+C stops both.
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
"$GODOT" --path . -- --host --world=dev --profile=p1 --name=Host "$@" &
HOST=$!
sleep 4
"$GODOT" --path . -- --join=127.0.0.1 --profile=p2 --name=Friend "$@" &
CLIENT=$!
trap 'kill $HOST $CLIENT 2>/dev/null' INT TERM EXIT
wait
