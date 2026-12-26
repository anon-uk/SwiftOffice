# SwiftOffice

A native Mac office suite for Word, Excel and PowerPoint files. It runs the ONLYOFFICE editing engine in a bare
JavaScript runtime, with a native interface and GPU drawing. No Electron, Chromium or web view.

## Build

Needs macOS 14 or later, the Xcode command line tools and Python 3.

```
Scripts/fetch-deps.sh        # Boost and fonts
Scripts/fetch-core.sh        # ONLYOFFICE core, for the converter
Scripts/build-engine.sh      # editing engine
Scripts/apply-patches.sh     # our changes to it; then run build-engine.sh again
python3 Scripts/build-converter.py
Scripts/bundle.sh            # .build/SwiftOffice.app
Scripts/dmg.sh               # dist/SwiftOffice-<version>.dmg
```

`QO_SIGN="Developer ID Application: …"` signs with your own certificate. Without it the app is signed for this Mac only.

## Test

```
Scripts/test-commands.sh                 # every command, on each kind of file, with undo
Scripts/test-writing.sh                  # autocorrect
Scripts/test-fonts.sh                    # actual font availability, fallback and save/reopen
Scripts/checks.sh                        # passwords, sounds, video, layouts and labels, in a debug build
Scripts/libreoffice.sh out files         # a second opinion on saved files, if LibreOffice is installed
python3 Tests/compat/test_patches.py     # file compatibility fixes
python3 Tests/mcp.py <path of swiftoffice-mcp> new|old   # the MCP server, with the app open
```

## Let an assistant work in open documents

SwiftOffice has an MCP server that works with any app that supports the Model Context Protocol. Turn it on in
Settings > Assistant, then add a local (stdio) server to your app with this command:

```
/Applications/SwiftOffice.app/Contents/Helpers/swiftoffice-mcp
```

Many apps take the same thing as JSON, which Settings can copy for you:

```json
{ "mcpServers": { "swiftoffice": { "command": "/Applications/SwiftOffice.app/Contents/Helpers/swiftoffice-mcp", "args": [] } } }
```

It can read and change documents that are open, and make new ones. It cannot save, close or delete files. SwiftOffice asks
before each app connects. Web services that only connect to MCP servers over the internet cannot reach it.

```
Scripts/ask.sh file "request"            # try the built-in assistant on a file, in a debug build
```

## Layout

- `Sources/SwiftOffice` - the Mac app. `Tools.swift` lists every tool once; the tabs and menus are both built from it
- `Sources/EngineHost` - runs the engine; portable, no interface code. `commands.js` holds what each tool does
- `Sources/AgentTools`, `Sources/swiftoffice-mcp` - what assistants can do, and the MCP server
- `Sources/PageRender` - draws pages with Metal, or Core Graphics for print and PDF
- `Sources/qo-convert` - converts Office files to and from the engine's format
- `patches/` - our changes to ONLYOFFICE, each with its date and a test
- `docs/roadmap.md`, `docs/core-review.md` - what is missing
- `vendor/` - ONLYOFFICE sources, fetched separately and not committed

Licensed under AGPL-3.0 (see `LICENSE`). Based on ONLYOFFICE, copyright Ascensio System SIA. See `docs/NOTICE.md`.
SwiftOffice is not affiliated with Ascensio System SIA or Microsoft.
