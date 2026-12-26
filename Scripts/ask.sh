#!/bin/zsh
# Try assistant requests on a file with Apple's model, without a window: ask.sh file "request" … Prints what changed. Nothing is saved.
cd "${0:A:h:h}"; B=".build/test/SwiftOffice Test.app/Contents/MacOS/SwiftOffice"
"$B" --assistant "$@" 2>&1 | grep -v " engine: " | cut -c1-600 & p=$!
( sleep ${QO_LIMIT:-80}; pkill -f "MacOS/SwiftOffice --assistant $1" ) 2>/dev/null & t=$!; wait $p; kill $t 2>/dev/null; true
