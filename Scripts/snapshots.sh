#!/bin/zsh
# Draw every dialog into .build/snaps, for the given files. Needs the test copy that try.sh makes.
cd "${0:A:h:h}"; Scripts/errors.sh || exit 1; A=".build/test/SwiftOffice Test.app/Contents"; cp .build/app/debug/SwiftOffice "$A/MacOS/snap"; cp Sources/EngineHost/Resources/*.js "$A/Resources/Engine/"
rm -rf .build/snaps; for f in "$@"; do "$A/MacOS/snap" --snapshots .build/snaps "$f" 2>&1 & done; wait; rm "$A/MacOS/snap"; ls .build/snaps | wc -l
