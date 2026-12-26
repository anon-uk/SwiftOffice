#!/bin/zsh
# Exercise the Stage inside a separate debug app built with Scripts/bundle.sh.
set -eu
ROOT="${0:A:h:h}"
APP="${1:-}"
MODE="${2:-}"
if [[ -z "$APP" || ! -x "$APP/Contents/MacOS/SwiftOffice" || $# -gt 2 ||
      ( -n "$MODE" && "$MODE" != "--live" && "$MODE" != "--capture" ) ]]; then
  print -u2 "usage: $0 /path/to/debug-test.app [--live|--capture]"
  exit 2
fi
PROGRAM="$APP/Contents/MacOS/SwiftOffice"
# A release ignores developer command-line flags and would open the normal app.
if ! LC_ALL=C grep -a -q -- '--stage-live-profile' "$PROGRAM"; then
  print -u2 "Stage profiling requires a debug app bundle; no app was opened."
  exit 2
fi
FIXTURE="$ROOT/Tests/fixtures/sample.pptx"

# Tests keep their documents in memory and do not update personal preferences.
if [[ "$MODE" == "--live" ]]; then
  QO_PROFILE_VISIBLE_WINDOW=1 "$PROGRAM" --stage-live-profile "$FIXTURE"
elif [[ "$MODE" == "--capture" ]]; then
  QO_PROFILE_VISIBLE_WINDOW=1 "$PROGRAM" --stage-live-profile "$FIXTURE" --capture-frames
else
  TEMP="$(mktemp -d "${TMPDIR:-/tmp}/swiftoffice-stage-profile.XXXXXX")"
  trap 'rm -rf "$TEMP"' EXIT
  python3 "$ROOT/Scripts/make-stage-profile.py" "$FIXTURE" "$TEMP/dense.pptx"
  "$PROGRAM" --stage-regression "$FIXTURE"
  "$PROGRAM" --stage-profile "$TEMP/dense.pptx"
fi
