#!/usr/bin/env bash
# Run the full GUT test suite headless. Usage: tools/run_tests.sh [extra gut args, e.g. -gselect=test_inventory]
# Exit code is non-zero if any test fails.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# Refresh imports and the global class cache (new class_name scripts are unknown until this runs).
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json "$@"
