#!/bin/bash
# Compiles everything except App/ (which has its own @main) together with the
# tests and runs them. No app bundle needed, so this stays out of the Xcode target.
set -euo pipefail

cd "$(dirname "$0")/.."
OUT=$(mktemp -d)/edit-index-tests

swiftc -O -o "$OUT" \
    Models/*.swift Services/*.swift Syntax/*.swift Theme/*.swift \
    Utilities/*.swift Views/*.swift Tests/*.swift

"$OUT"
