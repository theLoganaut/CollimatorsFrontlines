#!/bin/bash
# Renders a week's Shorts: every shot list in art_src/shorts/<week>/ (*.frame.json with
# frame_vertical.py, *.reel.json with reel.py, the rest with the trailer editor) into build/clips/<week>/.
# Usage: art_src/shorts/render_shorts.sh week-2026-11-23 [name-filter]
cd "$(dirname "$0")/../.."
W="$1"; F="${2:-}"
for f in art_src/shorts/"$W"/*.json; do
	case "$f" in *"$F"*) ;; *) continue;; esac
	if [[ "$f" == *.frame.json ]]; then python art_src/shorts/frame_vertical.py "$f"
	elif [[ "$f" == *.reel.json ]]; then python art_src/shorts/reel.py "$f" | head -1
	else python art_src/trailer/trailer_edit.py "$f" 2>&1 | tr '\r' '\n' | grep -E "wrote|rror"; fi
done
