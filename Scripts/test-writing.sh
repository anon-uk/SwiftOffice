#!/bin/zsh
# Check autocorrect against sample sentences.
cd "${0:A:h:h}"; [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]] && export SDKROOT=${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
mkdir -p .build/writing && swiftc -O Sources/SwiftOffice/Writing.swift Tests/writing/main.swift -o .build/writing/test && .build/writing/test
