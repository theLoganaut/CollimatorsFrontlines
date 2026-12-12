#!/bin/bash
# Co-op lockstep across real processes (Phase 21.8): a host and its guests,
# each its own headless Godot over LocalTransport, bots in every seat, a
# whole run. Passes when every process ends on the same command, result and
# state hash with no desyncs.
# Usage: tools/coop_procs.sh [pilots, default 2] [seed, default 91]
cd "$(dirname "$0")/.."
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
P=${1:-2}
SEED=${2:-91}
PORT=$((24700 + RANDOM % 200))
DIR=$(mktemp -d -t coopprocs.XXXXXX)
"$GODOT" --headless --path . -s tools/coop_procs.gd -- --role=host --pilots=$P --seat=0 --port=$PORT --seed=$SEED > "$DIR/0.txt" 2>&1 &
pids=($!)
for ((i = 1; i < P; i++)); do
	"$GODOT" --headless --path . -s tools/coop_procs.gd -- --role=join --pilots=$P --seat=$i --port=$PORT --seed=$SEED > "$DIR/$i.txt" 2>&1 &
	pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
fail=0
for ((i = 0; i < P; i++)); do
	line=$(grep "COOP_FINAL" "$DIR/$i.txt")
	echo "${line:-seat $i: no result}"
	grep -q "SCRIPT ERROR" "$DIR/$i.txt" && { grep -A3 "SCRIPT ERROR" "$DIR/$i.txt" | head -8; fail=1; }
done
finals=$(grep -h "COOP_FINAL" "$DIR"/*.txt | sed 's/seat=[0-9]* //' | sort -u | wc -l)
[ "$(grep -h COOP_FINAL "$DIR"/*.txt | wc -l)" -eq "$P" ] || fail=1
[ "$finals" -eq 1 ] || fail=1
grep -h "COOP_FINAL" "$DIR"/*.txt | grep -qv "desyncs=0" && fail=1
grep -h "COOP_FINAL" "$DIR"/*.txt | grep -qv "over=true" && fail=1
[ $fail -eq 0 ] && echo "== co-op processes in step" || echo "== co-op processes OUT OF STEP (logs in $DIR)"
exit $fail
