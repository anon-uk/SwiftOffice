#!/bin/zsh
# Apply our changes to the pinned ONLYOFFICE sources. Safe to run again: patches already in place are skipped.
set -euo pipefail
cd "${0:A:h:h}"
for r in core sdkjs; do for p in patches/$r/*.patch; do
  if git -C vendor/$r apply --check "$PWD/$p" 2>/dev/null; then git -C vendor/$r apply "$PWD/$p"; echo "applied $r/${p:t}"
  elif git -C vendor/$r apply --check -R "$PWD/$p" 2>/dev/null; then echo "already there: $r/${p:t}"
  else echo "note: $r/${p:t} does not apply on its own (a later patch may have changed the same lines)"; fi
done; done
# These two include other files, which the converter build does not notice changing.
touch vendor/core/OOXML/PPTXFormat/Logic/pri/pptx_format_logic.cpp vendor/core/OOXML/Projects/Linux/DocxFormatLib/docx_format_logic.cpp
