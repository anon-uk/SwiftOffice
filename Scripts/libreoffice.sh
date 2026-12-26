#!/bin/zsh
# Open files in LibreOffice, if it is installed, and save each as a PDF: libreoffice.sh out-folder files…  A second opinion on what SwiftOffice writes.
S=/Applications/LibreOffice.app/Contents/MacOS/soffice; [[ -x $S ]] || { echo "LibreOffice is not installed"; exit 2; }
OUT="${1:A}"; shift; mkdir -p "$OUT"; P="file://${OUT// /%20}/profile"
"$S" --headless "-env:UserInstallation=$P" --convert-to pdf --outdir "$OUT" "$@" >/dev/null 2>&1 & k=$!; for i in {1..200}; do kill -0 $k 2>/dev/null || break; sleep 0.25; done; kill $k 2>/dev/null
for f in "$@"; do o="$OUT/${${f:t}:r}.pdf"; [[ -s "$o" ]] && echo "ok     LibreOffice opens ${f:t}" || echo "FAILED LibreOffice cannot open ${f:t}"; done
