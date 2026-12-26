#!/bin/zsh
# Fetch build dependencies into vendor/ and the bundled fonts. Verifies Boost's checksum.
set -euo pipefail
ROOT="${0:A:h:h}"; cd "$ROOT"
SHA=1bed88e40401b2cb7a1f76d4bab499e352fa4d0c5f31c0dbae64e24d34d7513b
F=vendor/downloads/boost_1_86_0.tar.bz2
mkdir -p vendor/downloads vendor/boost Sources/SwiftOffice/Resources/Fonts
fonts() {
  local base=https://raw.githubusercontent.com/google/fonts/main/ofl d=Sources/SwiftOffice/Resources/Fonts
  for s in Regular Bold Italic BoldItalic; do
    curl -fsS --max-time 100 -o "$d/Carlito-$s.ttf" "$base/carlito/Carlito-$s.ttf"
    curl -fsS --max-time 100 -o "$d/Caladea-$s.ttf" "$base/caladea/Caladea-$s.ttf"
  done
  curl -fsS -o "$d/Carlito-OFL.txt" "$base/carlito/OFL.txt"; curl -fsS -o "$d/Caladea-OFL.txt" "$base/caladea/OFL.txt"
}
fonts & FP=$!
[[ -f "$F" ]] || curl -fsS -o "$F" https://archives.boost.io/release/1.86.0/source/boost_1_86_0.tar.bz2
echo "$SHA  $F" | shasum -a 256 -c -
# Only headers and the few compiled sources are needed.
[[ -d vendor/boost/boost_1_86_0 ]] || tar -xjf "$F" -C vendor/boost boost_1_86_0/boost boost_1_86_0/libs/filesystem/src boost_1_86_0/LICENSE_1_0.txt
wait $FP
