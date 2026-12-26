#!/bin/zsh
# Run qo-probe on each argument in parallel; output stays grouped per argument.
ROOT="${0:A:h:h}"; export QO_SDK="${QO_SDK:-$ROOT/vendor/sdkjs/deploy/sdkjs}"
export QO_CONVERT="$ROOT/.build/converter/qo-convert" QO_FONTS="$ROOT/Sources/SwiftOffice/Resources/Fonts" QO_OUT="${QO_OUT:-$ROOT/.build/pages}"
export QO_FONT_CACHE="${QO_FONT_CACHE:-$ROOT/.build/fonts.plist}"
mkdir -p "$QO_OUT"
T=$(mktemp -d); typeset -a pids; i=0; rc=0
for a in "$@"; do i=$((i+1)); "${QO_PROBE:-$ROOT/.build/release/qo-probe}" "$a" > "$T/$i" 2>&1 & pids+=($!); done
for p in $pids; do wait $p || rc=1; done
for n in {1..$i}; do cat "$T/$n"; done
exit $rc
