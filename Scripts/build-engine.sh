#!/bin/zsh
# Fetch ONLYOFFICE sdkjs (pinned) and build the bundles SwiftOffice loads.
set -euo pipefail
ROOT="${0:A:h:h}"
PIN=9d21388
SDK="$ROOT/vendor/sdkjs"
if [[ ! -d "$SDK" ]]; then
  git clone --quiet --depth 1 --filter=blob:none --sparse https://github.com/ONLYOFFICE/sdkjs.git "$SDK"
  git -C "$SDK" sparse-checkout set common word cell slide configs build pdf/src vendor tools visio
  git -C "$SDK" fetch -q --depth 1 --filter=blob:none origin 9d2138866d929be32f1d107e8b5bfae36156e097; git -C "$SDK" checkout -q FETCH_HEAD
fi
HAVE=$(git -C "$SDK" rev-parse --short=7 HEAD)
[[ "$HAVE" == "$PIN"* ]] || echo "warning: sdkjs is at $HAVE, SwiftOffice was tested with $PIN" >&2
python3 "$SDK/build/build.py" --product word --product cell --product slide
cp "$SDK/vendor/xregexp-all-min.js" "$SDK/deploy/sdkjs/common/"
