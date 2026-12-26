#!/bin/zsh
# Compile the app quickly and list what is wrong, or say that it built.
cd "${0:A:h:h}"; export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
out=$(swift build -c debug --product SwiftOffice --scratch-path .build/app 2>&1 | sed 's/\x1b\[[0-9;]*m//g'); e=$(print -r -- "$out" | grep -E "error:" | grep -vE "Build failed|SwiftCompile|SwiftDriver|Command line|^ *[|\`]" | sed 's/.*Sources/Sources/' | sort -u)
[[ -n "$e" ]] && { print -r -- "$e" | cut -c1-260 | head -${1:-25}; exit 1; }; print -r -- "$out" | grep -E "Compiling|Build complete|Build failed" | tail -1
