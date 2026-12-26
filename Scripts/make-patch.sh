#!/bin/zsh
# Write what changed in vendor/<repo> since the saved patches as a new patch: make-patch.sh core|sdkjs name "What was wrong." "Test"
set -euo pipefail
cd "${0:A:h:h}"; R=$1; V="$PWD/vendor/$R"; W=$(mktemp -d); OUT="patches/$R/$2.patch"
files=("${(@f)$(git -C "$V" status --short --untracked-files=all | awk '{print $2}' | grep -v '^deploy/\|^node_modules/\|^build/')}")
git -C "$W" init -q; for f in $files; do mkdir -p "$W/${f:h}"; git -C "$V" show "HEAD:$f" > "$W/$f" 2>/dev/null || rm -f "$W/$f"; done
for p in patches/$R/*.patch; do [[ "$p" == "$OUT" ]] || git -C "$W" apply --whitespace=nowarn --include='*' "$PWD/$p" || { echo "cannot apply $p"; exit 1; }; done
git -C "$W" add -A; git -C "$W" -c user.name=x -c user.email=x commit -qm base --allow-empty; for f in $files; do mkdir -p "$W/${f:h}"; cp "$V/$f" "$W/$f"; done; git -C "$W" add -A -N
{ echo "SwiftOffice modification, $(date +%F), of ONLYOFFICE $R by Ascensio System SIA (AGPL v3)."; echo "$3"; echo "Test: $4"; echo; git -C "$W" diff --no-color; } > "$OUT"; rm -rf "$W"; grep -c '^@@' "$OUT"
