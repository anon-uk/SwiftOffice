#!/bin/zsh
# Try passwords, sounds, layouts, video, models and macros on the given files (or the samples), one process for each. Needs the test copy that try.sh makes.
cd "${0:A:h:h}"; Scripts/errors.sh >/dev/null || { Scripts/errors.sh; exit 1; }; A=".build/test/SwiftOffice Test.app/Contents"; cp .build/app/debug/SwiftOffice "$A/MacOS/check"; cp Sources/EngineHost/Resources/*.js "$A/Resources/Engine/"
rsync -a --delete vendor/sdkjs/deploy/sdkjs/ "$A/Resources/sdkjs/" 2>/dev/null; [[ $# -gt 0 ]] || { mkdir -p .build/vba; for x in "docx docm doc" "xlsx xlsm sheet" "pptx pptm show"; do set -- ${=x}; python3 -I Tests/compat/vba.py Tests/fixtures/sample.$1 .build/vba/macros-$1.$2 Module1=Tests/vba/$3.bas; done
  set -- Tests/fixtures/sample.docx Tests/fixtures/sample.xlsx Tests/fixtures/sample.pptx .build/vba/macros-docx.docm .build/vba/macros-xlsx.xlsm .build/vba/macros-pptx.pptm; }
cp .build/converter/qo-convert "$A/Helpers/swiftoffice-convert" 2>/dev/null; rm -rf .build/checks; for f in "$@"; do timeout 80 "$A/MacOS/check" --checks .build/checks "$f" 2>&1 | grep -E "^ok|^FAILED|exception|^share|^new win" & done; wait; rm "$A/MacOS/check"
find .build/checks -name '*.*x' -not -name 'locked*' -o -name '*.*m' | sort | tr '\n' '\0' | xargs -0 python3 -I Tests/compat/wellformed.py
