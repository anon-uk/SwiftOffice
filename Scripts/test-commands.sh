#!/bin/zsh
# Run every command against each kind of document, four processes at a time.
ROOT="${0:A:h:h}"; T=$(mktemp -d); typeset -a pids
for k in document:docx spreadsheet:xlsx presentation:pptx; do n=${k%:*}; cat "$ROOT/Tests/commands/common.js" "$ROOT/Tests/commands/$n.js" > "$T/$n.js"
  QO_EVAL="$T/$n.js" "$ROOT/Scripts/probe.sh" "$ROOT/Tests/fixtures/sample.${k#*:}" > "$T/$n.txt" 2>&1 & pids+=($!); done
# Slides made from a layout, for the outline.
cat "$ROOT/Tests/commands/common.js" "$ROOT/Tests/commands/outline.js" > "$T/outline.js"; B=$(find "$ROOT/.build/package" "$ROOT/.build/test" -name blank.pptx 2>/dev/null | head -1); [[ -n "$B" ]] && { QO_OUT="$T/outline" QO_EVAL="$T/outline.js" "$ROOT/Scripts/probe.sh" "$B" > "$T/outline.txt" 2>&1 & pids+=($!); }
wait $pids; cat "$T"/*.txt
# Everything above ends in one saved file for each kind. Each has to open again here.
for e in docx xlsx pptx; do (QO_OUT="$T/again" "$ROOT/Scripts/probe.sh" "$ROOT/.build/pages/saved-sample.$e" > "$T/again-$e" 2>&1; if grep -q "xception" "$T/again-$e" || ! grep -q "laid out" "$T/again-$e"; then echo "THREW  the saved $e does not open again: $(grep xception "$T/again-$e" | head -1 | cut -c1-200)"; else echo "  reopened saved $e"; fi) & done; wait
