#!/bin/zsh
# Package .build/SwiftOffice.app as dist/SwiftOffice-<version>.dmg, with a shortcut to Applications.
set -euo pipefail
cd "${0:A:h:h}"; # Built in a folder of its own, so a copy of the app that is running is never replaced underneath itself.
export QO_APP="$PWD/.build/package/SwiftOffice.app"; APP="$QO_APP"; mkdir -p .build/package; QO_FAST= Scripts/bundle.sh
if LC_ALL=C grep -rqaF "$HOME/" "$APP"; then echo "The app contains the path of your home folder. Not packaged."; exit 1; fi
V=$(plutil -extract CFBundleShortVersionString raw $APP/Contents/Info.plist); OUT=dist/SwiftOffice-$V.dmg; S=$(mktemp -d)
mkdir -p dist; ditto "$APP" "$S/SwiftOffice.app"; ln -s /Applications "$S/Applications"; cp docs/NOTICE.md "$S/Read Me - Licenses.md"
hdiutil create -volname "SwiftOffice" -srcfolder "$S" -fs APFS -format ULMO -ov -quiet "$OUT"; rm -rf "$S"
[[ -n "${QO_SIGN:-}" ]] && codesign --sign "$QO_SIGN" "$OUT"
hdiutil verify -quiet "$OUT" && ls -lh "$OUT" | awk '{print $5, $9, $10}' && shasum -a 256 "$OUT"
