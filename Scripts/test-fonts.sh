#!/bin/zsh
# Verify genuine font choices, cached catalog behavior and document-safe aliases.
set -euo pipefail
ROOT="${0:A:h:h}"; T=$(mktemp -d); export QO_FONT_CACHE="$T/fonts.plist"; trap 'rm -rf -- "$T"' EXIT
# Derive a synthetic file from the existing test fixture, not a user's document.
python3 - "$ROOT/Tests/fixtures/sample.docx" "$T/fonts.docx" <<'PY'
import sys, zipfile
src, dst = sys.argv[1:]
with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, 'w', zipfile.ZIP_DEFLATED) as zout:
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename == 'word/styles.xml':
            data = data.replace(b'"Arial"', b'"Calibri"').replace(b'"Georgia"', b'"Cambria"')
            assert b'Calibri' in data and b'Cambria' in data
        zout.writestr(info.filename, data)
PY
cat > "$T/lookup.js" <<'JS'
(function () {
    function file(n) { var info = AscFonts.g_fontApplication.GetFontInfo(n, 0), face = info.GetNeedInfo(0); return AscFonts.g_font_files[face.index].Id.split('/').pop(); }
    return 'Resolved Calibri=' + file('Calibri') + '; Cambria=' + file('Cambria');
})();
JS
# An explicit QO_NO_OFFICE simulates Office not being installed, even on a Mac that has it.
for mode in cold warm; do
    QO_NO_OFFICE=1 QO_FONT_CATALOG_TEST=1 QO_PAGES=1 QO_OUT="$T/$mode" QO_EVAL="$T/lookup.js" "$ROOT/Scripts/probe.sh" "$T/fonts.docx" > "$T/$mode.log" 2>&1
    cat "$T/$mode.log"
    grep -q 'ok font picker:' "$T/$mode.log"
    # If a real family is independently installed on this Mac, it is legitimate to use it.
    if grep -q 'Calibri -> Carlito' "$T/$mode.log"; then grep -Eq 'Resolved Calibri=Carlito[^;]*;' "$T/$mode.log"; fi
    if grep -q 'Cambria -> Caladea' "$T/$mode.log"; then grep -Eq 'Cambria=Caladea' "$T/$mode.log"; fi
    python3 - "$T/$mode/saved-fonts.docx" <<'PY'
import sys, zipfile, xml.etree.ElementTree as ET
with zipfile.ZipFile(sys.argv[1]) as z:
    names = set()
    for part in ('word/document.xml', 'word/styles.xml', 'word/fontTable.xml'):
        if part not in z.namelist(): continue
        root = ET.fromstring(z.read(part))
        names.update(v for e in root.iter() for v in e.attrib.values())
    assert {'Calibri','Cambria'} <= names, 'Named document fonts were lost on save'
print('ok original Office font names preserved in saved DOCX')
PY
    env -u QO_EVAL QO_NO_OFFICE=1 QO_PAGES=0 QO_OUT="$T/reopen-$mode" "$ROOT/Scripts/probe.sh" "$T/$mode/saved-fonts.docx" | grep 'laid out'
done
# Also confirm any genuinely installed Office faces remain selectable when enabled.
env -u QO_NO_OFFICE QO_FONT_CATALOG_TEST=1 QO_PAGES=0 QO_OUT="$T/office" "$ROOT/Scripts/probe.sh" "$T/fonts.docx" > "$T/office.log" 2>&1
cat "$T/office.log"; grep -q 'ok font picker:' "$T/office.log"
