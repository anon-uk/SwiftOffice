# Matching Microsoft Office, point by point

Compared with Word, Excel and PowerPoint for Mac on 2026-12-25, side by side on the same files. "Same" means checked on screen. "Built" means written and tested in the engine, but not yet compared on screen.

## Window
| | Office | SwiftOffice |
|---|---|---|
| Title bar height; window buttons | 40 pt; at 19, 42, 65 across, 20 down | Same |
| Left side | AutoSave, Home, Save, Undo, Redo, Print, … | Same order. Undo has no history list yet |
| Middle | File name, "Saved to my Mac". Clicking it shows Name and Place, applied when you click away | Same. No Browse Version History, which Word greys out for files on the Mac |
| Right side | Comments, Editing, Share, Search | Same. Editing has no "Viewing" choice yet |
| Tabs | 13 pt, white line under the open one, click it again to fold the ribbon | Same look; folding built |
| Ribbon | Solid rounded panel, 73 pt, groups fold into one button when narrow | Same |
| Size at 100%; weight of letters | An inch is 72 points; macOS's normal weight | Same since 2026-12-25. Everything was a third too large and text too thin before |
| Status bar | 27 pt, page, words, language, views, zoom | Same. No accessibility checker or web layout |

## Dialogs and panes
| | Status |
|---|---|
| Font (Font, Advanced) | Same settings, with all 17 underline styles, underline color, scale, kerning, emphasis marks, outline, shadow, emboss and engrave. Word files keep them. Old-style figures are kept but not drawn |
| Paragraph (both pages), Tabs | Same layout |
| Format Cells (six pages) | Same pages, with diagonal borders, vertical text and Excel's 18 patterns |
| Color menu | Same grid and shades. Theme colors stay linked to the theme |
| Format Shape, Format Picture, Format Background | Solid, gradient, picture and pattern fills; shadow, inner shadow, glow, soft edges, reflection. Compared with PowerPoint. 3-D bevel, depth, rotation and perspective are compared with LibreOffice; every bevel is drawn as a round one |
| Styles pane, New Style | Built, with Manage Styles: apply, update to match the selection, delete |
| Borders and Shading (three pages), Document, Columns, Bullets and Numbering | Same layout. Page borders and page settings open correctly in Word |
| Sort, Data Validation, Paste Special, Goal Seek, Define Name, Go To | Same layout. Sort applied on screen; the others are tested in the engine |
| PivotTable and its field pane | Works on screen, and Excel opens the result. Dates, numbers and labels can be grouped, slicers filter it, and calculated fields work |
| Find and Replace | Replaces in values and formulas, on a sheet or in the workbook. Built |
| Sparklines | Line, column, win/loss. Excel shows them |
| Ruler in Word | Shows indents and tabs. Dragging is built, not yet compared |
| Presenter View | Timer, next slide, notes, controls. Seen on one display only |
| Slide sections, Slide Master view | Sections and master editing work; PowerPoint shows the sections |
| Draw tab | Pens, highlighter, eraser. Ink is saved as shapes, which Office shows but does not treat as ink |
| SmartArt | 25 layouts, with a text pane, adding and moving shapes, and changing the layout afterwards |
| Protected sheets | Lock on the tab; typing, pasting and replacing are refused. A password can be set and checked |

## Animation
| | Status |
|---|---|
| Animations tab, Animation Pane, Effect Options, start, duration, delay, order | Same layout. 25 entrance, 15 emphasis, 25 exit effects and 10 paths. PowerPoint reads them back in the right order |
| Transitions | 16, with their directions, duration and timing, saved in PowerPoint's own format. Morph moves objects, words or characters. The 3-D ones play as a fade. Sounds: 12 of our own, or any WAV file |
| Preview on the slide, Reading View, slide show with effects | Same. Keys: B, W, number and Return, Home, End |
| Animation Painter, triggers by clicking an object | Built, and tested in the engine |
| Smooth start and end; paths drawn as lines, a curve or freehand | Built, and tested in the engine |
| Interface | Ribbon, tabs, panes, the text cursor and the cell selection glide. Off with Reduce Motion, or in Settings > Edit |

## Behavior
| | Status |
|---|---|
| First click in a window behind selects at once | Same |
| Clicking a filled shape selects it | Same (did not work before 2026-12-25) |
| Square handles, round turn handle, yellow shape handles | Same |
| Tools that cannot be used are greyed | For viewing, protected sheets, selected objects, text and tracked changes |
| Undo and Redo after every command | Tested for all commands |
| Menus and right-click menus follow the kind of document | Built, in Office's order |
| Shortcuts: ⌘D, ⌥⌘M, ⌘1, ⌘T, ⇧⌘A, ⇧⌘K, ⇧⌘D, ⌘Y, ⌥⌘R | Built |

## Assistants
| | Status |
|---|---|
| Assistant pane | On Apple's built-in model, off until turned on. Writes, rewrites, summarizes, makes tables and slides, and finds formulas. The sheet's engine does the arithmetic, not the model. Needs macOS 26 and Apple Intelligence |
| MCP server | For any app that supports MCP over standard input and output, in the 2026-07-28 revision and the four before it. 17 tools. Off until turned on, and asks about each app. Tested with our own client; not yet with other companies' apps |

## Added on 2026-12-25
| | Status |
|---|---|
| Undo and Redo lists | Built. Names each action |
| Editing, Reviewing, Viewing | Built. Nothing can be changed while viewing, by typing, tools or assistants |
| Mailings | Recipients from a spreadsheet or text file, greeting, address block, fields, preview, letters to a new document or the printer; 9 label sheets; 6 envelopes. Missing: sending by email |
| Macros | JavaScript for the ONLYOFFICE interface, saved in the file; can be recorded. Never run by themselves, and ask before the first one that came with a file. One that does not end is stopped after 20 seconds and undone. Visual Basic macros cannot run |
| Page Break Preview | On screen. Breaks can be dragged |
| Slide outline | Built. For reading and moving between slides, not yet for typing |
| Handout and Notes Master | On screen |

| Web Layout, Draft and Outline in Word | Built. The first two on pictures of the pages; Outline moves headings with what is under them |
| Page Layout view in Excel | Built. Cells are chosen on the page and typed in the formula bar |
| Files with a password to open | Word, Excel and PowerPoint, as Office encrypts them. Checked with a separate program, `Tests/compat/encryption.py` |
| Record tab | Timings, narration, export to video at 720p, 1080p or 4K. Narration is saved as each slide's transition sound. Not tried with a microphone |
| Icons | 54 of our own, inserted as shapes |
| 3-D models | USDZ, OBJ, STL and others, placed as a picture from the side you choose |
| VoiceOver | Reads the paragraph, the selection and each cell. Not tried by ear |
| Share | Sends the saved file, or a copy of an unsaved document as it is now. `Scripts/checks.sh` clicks the button and counts the destinations |

## The former limits, taken on later on 2026-12-25
| | Status |
|---|---|
| 3-D transitions | Built: all 29, from Cube and Doors to Page Curl, Vortex and Origami, with Office's options and names in the file. Drawn with depth on the graphics chip, also in exported videos. The movements are our own and will not match PowerPoint's frame by frame |
| Video and audio | Built: insert, play in the show and in exported videos, start by itself or on a click, loop, hide, volume (Playback tab). Clips in existing files play too. No trimming |
| Narration | Built: saved as a sound on each slide that starts by itself, as PowerPoint does |
| Screen recording | Built, through the picker of macOS 15 or later. Not tried: it needs a person to choose what to record |
| 3-D models | Built: models in Office files stay in the file, also after moving or resizing their picture. Your own can be put in the file as a model (off at first, because PowerPoint has not opened one yet) or as a picture. They are turned only while inserting |
| Visual Basic | Built: .docm, .xlsm and .pptm keep their macros byte for byte. Macros can be read and run in Macros: the language itself, and the objects used most in Excel, Word and PowerPoint. Forms, events that run by themselves, other programs, files and the network are left out. The code cannot be edited here |
| Email merge | Built: drafts or sent messages through Mail, as text, PDF or Word attachment. Never tried with a real message |
| Bevels | Built: 12 different profiles. Approximations |
| Outline of a presentation | Built: typing, new lines, levels |
| Memory | The whole app with one document open: 253 MB, was 391. With three: 558 MB, was 706. The engine's part of a document is 80 to 105 MB, was about 210; most of the rest is windows and drawing |

## Known limits
Everything above marked "Built" is tested in the engine and by `Scripts/checks.sh`; files are checked part by part by `Tests/compat/wellformed.py` and opened in LibreOffice by `Scripts/libreoffice.sh`. They have not been opened in Microsoft Office since these features were added.
Things only a person can try: the microphone, screen recording, sending email, VoiceOver by ear, dragging page breaks, and connecting an assistant.
