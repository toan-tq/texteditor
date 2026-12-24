#!/bin/zsh
# Build one evidence harness together with the app's own sources, then run it.
#   docs/evidence/2026-12-18/run.sh <harness> [args...]
# Example: docs/evidence/2026-12-18/run.sh bench8 current ruler 5
# BUILD_ONLY=1 compiles without running.
set -e
EV="${0:A:h}"
ROOT="${EV:h:h:h}"
OUT="${TMPDIR:-/tmp}/texteditor-evidence"
mkdir -p "$OUT"
name="$1"; shift
[[ -d "$EV/$name" ]] || { echo "unknown harness: $name"; exit 1; }
cd "$ROOT"
if [[ -f "$EV/$name/SOURCES" ]]; then srcs=(${=$(<"$EV/$name/SOURCES")}); else srcs=(Models/*.swift Services/*.swift Syntax/*.swift Theme/*.swift Utilities/*.swift Views/*.swift); fi
swiftc -O -o "$OUT/$name" $srcs "$EV/$name"/*.swift
[[ -n "$BUILD_ONLY" ]] && { echo "built $OUT/$name"; exit 0; }
"$OUT/$name" "$@" 2>&1 | grep -v '^20[0-9][0-9]-'
