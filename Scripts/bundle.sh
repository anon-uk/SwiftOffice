#!/bin/zsh
# Build SwiftOffice.app in .build/. Needs build-engine.sh and build-converter.py to have run.
set -euo pipefail
ROOT="${0:A:h:h}"; cd "$ROOT"
APP="${QO_APP:-$ROOT/.build/SwiftOffice.app}"; C="$APP/Contents"; VERSION="${QO_VERSION:-0.1.0}"
SDK="$ROOT/vendor/sdkjs/deploy/sdkjs"
# The macOS 27 SDK's SwiftUI needs a compiler plugin that only Xcode has.
if [[ -z "${SDKROOT:-}" && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]] && ! xcode-select -p | grep -q Xcode; then
  export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
# QO_FAST=1 compiles only what changed, without optimizing: for checking looks and behaviour, never for a release.
CONF=release; [[ -n "${QO_FAST:-}" ]] && CONF=debug
for product in SwiftOffice swiftoffice-mcp; do swift build -c $CONF --product $product --scratch-path .build/app 2>&1 | grep -E "error:|warning: unre|Build" || true; done
[[ -x .build/app/$CONF/SwiftOffice && -x .build/app/$CONF/swiftoffice-mcp && -x .build/converter/qo-convert ]]

# The SmartArt layouts the Insert menu offers.
smart() { mkdir -p "$C/Resources/sdkjs/common/SmartArts"/{SmartArtData,SmartArtDrawing}; cp "$SDK/common/SmartArts/SmartArtDrawing/SmartArtDrawings.bin" "$C/Resources/sdkjs/common/SmartArts/SmartArtDrawing/"
  for n in Basic_Block_List Vertical_Bullet_List Horizontal_Bullet_List Vertical_Block_List Basic_Process Accent_Process Basic_Timeline Basic_Chevron_Process Step_Down_Process Basic_Cycle Text_Cycle Block_Cycle Radial_Cycle Hierarchy Organization_Chart Horizontal_Hierarchy Basic_Venn Balance Basic_Target Funnel Basic_Matrix Titled_Matrix Basic_Pyramid Inverted_Pyramid Segmented_Pyramid; do cp "$SDK/common/SmartArts/SmartArtData/$n.bin" "$C/Resources/sdkjs/common/SmartArts/SmartArtData/"; done; }
# Quick mode only swaps the program and my scripts into an app that is already complete.
if [[ -n "${QO_FAST:-}" && -f "$C/Info.plist" && -d "$C/Resources/sdkjs/word" ]]; then
  vtool -set-build-version macos 14.0 "$(plutil -extract Version raw "${SDKROOT:-$(xcrun --show-sdk-path)}/SDKSettings.plist")" -replace -output "$C/MacOS/SwiftOffice" .build/app/$CONF/SwiftOffice 2>/dev/null
  chmod +x "$C/MacOS/SwiftOffice"; cp Sources/EngineHost/Resources/*.js "$C/Resources/Engine/"
  [[ -d "$C/Resources/sdkjs/common/SmartArts" ]] || smart
  cp .build/app/$CONF/swiftoffice-mcp "$C/Helpers/"; codesign --force --options runtime --sign - "$C/Helpers/swiftoffice-mcp" 2>/dev/null
  codesign --force --options runtime --entitlements Scripts/app.entitlements --sign - "$APP" 2>/dev/null; exit 0
fi
rm -rf "$APP"; mkdir -p "$C"/{MacOS,Helpers,Resources/{Engine,Templates,Licenses,sdkjs/common/{Native,libfont,Charts,Drawings/Format}}}
# SwiftPM records the oldest macOS we support as the SDK, and macOS then shows the app in its old look.
# Record the SDK it was really built with, so it gets the current design (Liquid Glass).
SDKVER=$(plutil -extract Version raw "${SDKROOT:-$(xcrun --show-sdk-path)}/SDKSettings.plist")
vtool -set-build-version macos 14.0 "$SDKVER" -replace -output "$C/MacOS/SwiftOffice" .build/app/$CONF/SwiftOffice 2>/dev/null
chmod +x "$C/MacOS/SwiftOffice"; cp .build/converter/qo-convert "$C/Helpers/swiftoffice-convert"; cp .build/app/$CONF/swiftoffice-mcp "$C/Helpers/"
# The linker leaves the paths of the build folder, and with them the name of whoever built it, in the programs.
[[ $CONF == release ]] && strip -S -x "$C/MacOS/SwiftOffice" "$C/Helpers/swiftoffice-mcp" 2>/dev/null
cp Sources/EngineHost/Resources/*.js "$C/Resources/Engine/"
cp -R Sources/SwiftOffice/Resources/Fonts "$C/Resources/Fonts"; mv "$C"/Resources/Fonts/*.txt "$C/Resources/Licenses/"
python3 Scripts/make-templates.py "$C/Resources/Templates"
# Engine scripts without comments: the same behaviour, less memory, faster start.
for k in word cell slide; do for f in sdk-all-min.js sdk-all.js; do
  mkdir -p .build/engine/$k "$C/Resources/sdkjs/$k"
  if [[ ! -s .build/engine/$k/$f || "$SDK/$k/$f" -nt .build/engine/$k/$f || Scripts/strip-js.py -nt .build/engine/$k/$f ]]; then python3 Scripts/strip-js.py "$SDK/$k/$f" .build/engine/$k/$f & fi
done; done; wait
for k in word cell slide; do cp .build/engine/$k/sdk-all*.js "$C/Resources/sdkjs/$k/"; done
cp "$SDK/common/xregexp-all-min.js" "$C/Resources/sdkjs/common/"
cp "$SDK"/common/Native/{native,jquery_native}.js "$C/Resources/sdkjs/common/Native/"
smart
cp -R "$SDK/common/libfont/engine" "$C/Resources/sdkjs/common/libfont/"
cp "$SDK/common/Charts/ChartStyles.js" "$C/Resources/sdkjs/common/Charts/"
cp "$SDK/common/Drawings/Format/path-boolean-min.js" "$C/Resources/sdkjs/common/Drawings/Format/"
cp vendor/sdkjs/LICENSE "$C/Resources/Licenses/SwiftOffice and ONLYOFFICE - AGPL-3.0.txt"
cp vendor/sdkjs/3DPARTY.md "$C/Resources/Licenses/sdkjs third-party.md"; cp vendor/core/3DPARTY.md "$C/Resources/Licenses/core third-party.md"
cp vendor/boost/boost_1_86_0/LICENSE_1_0.txt "$C/Resources/Licenses/Boost.txt"
[[ -f docs/NOTICE.md ]] && cp docs/NOTICE.md "$C/Resources/Licenses/NOTICE.md"
if [[ ! -f .build/AppIcon.icns || Scripts/make-icon.swift -nt .build/AppIcon.icns ]]; then
  I="$ROOT/.build/AppIcon.iconset"; mkdir -p "$I"; swift Scripts/make-icon.swift "$I"; iconutil -c icns "$I" -o .build/AppIcon.icns
fi
cp .build/AppIcon.icns "$C/Resources/"

type() { cat <<X
<dict><key>CFBundleTypeName</key><string>$1</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Alternate</string>
<key>NSDocumentClass</key><string>OfficeDocument</string><key>LSItemContentTypes</key><array><string>$2</string></array></dict>
X
}
cat > "$C/Info.plist" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>NSAppleEventsUsageDescription</key><string>SwiftOffice hands the messages of an email merge to Mail.</string>
<key>NSMicrophoneUsageDescription</key><string>SwiftOffice records your voice with your slides or your screen when you use Record in a presentation.</string>
<key>CFBundleName</key><string>SwiftOffice</string><key>CFBundleDisplayName</key><string>SwiftOffice</string>
<key>CFBundleIdentifier</key><string>org.swiftoffice.SwiftOffice</string><key>CFBundleExecutable</key><string>SwiftOffice</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSPrincipalClass</key><string>NSApplication</string><key>NSHighResolutionCapable</key><true/><key>NSSupportsAutomaticTermination</key><false/>
<key>NSHumanReadableCopyright</key><string>Based on ONLYOFFICE, copyright Ascensio System SIA. AGPL-3.0.</string>
<key>CFBundleDocumentTypes</key><array>
$(type "Word Document" org.openxmlformats.wordprocessingml.document)
$(type "Word Document with Macros" org.openxmlformats.wordprocessingml.document.macroenabled)
$(type "Excel Workbook" org.openxmlformats.spreadsheetml.sheet)
$(type "Excel Workbook with Macros" org.openxmlformats.spreadsheetml.sheet.macroenabled)
$(type "PowerPoint Presentation" org.openxmlformats.presentationml.presentation)
$(type "PowerPoint Presentation with Macros" org.openxmlformats.presentationml.presentation.macroenabled)
</array></dict></plist>
X
plutil -lint "$C/Info.plist" >/dev/null
SIGN="${QO_SIGN:--}"
for h in swiftoffice-convert swiftoffice-mcp; do codesign --force --options runtime --sign "$SIGN" "$C/Helpers/$h"; done
codesign --force --options runtime --entitlements Scripts/app.entitlements --sign "$SIGN" "$APP"
codesign --verify --deep --strict "$APP" && du -sh "$APP"
