#!/bin/zsh
# Rebuild quickly (QO_FAST= for an optimized build) into a copy used only for testing, restart that copy, and open the given files.
# The app in .build/SwiftOffice.app, and any window open in it, is left alone.
cd "${0:A:h:h}"; export QO_APP="$PWD/.build/test/SwiftOffice Test.app"; mkdir -p .build/test
if [[ ! -d "$QO_APP" ]]; then cp -R .build/SwiftOffice.app "$QO_APP"; for k v in CFBundleIdentifier org.swiftoffice.Test CFBundleName "SwiftOffice Test" CFBundleDisplayName "SwiftOffice Test"; do plutil -replace $k -string "$v" "$QO_APP/Contents/Info.plist"; done; fi
for p in $(pgrep -f "$QO_APP/Contents/MacOS/SwiftOffice"); do kill $p; done
Scripts/errors.sh >/dev/null || { Scripts/errors.sh; exit 1; }; errors=$(QO_FAST=${QO_FAST-1} Scripts/bundle.sh 2>&1 | grep "error:" | grep -v SwiftDriver | sed 's#/Users.*/Sources/#Sources/#' | sort -u); [[ -n "$errors" ]] && { echo "$errors"; exit 1; }
open -g -n -a "$QO_APP" --args -ApplePersistenceIgnoreState YES; sleep 1.5; [[ $# -gt 0 ]] && open -g -a "$QO_APP" "$@"; sleep 3; pgrep -f "$QO_APP/Contents/MacOS/SwiftOffice"
