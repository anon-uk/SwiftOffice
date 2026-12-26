# Presentation rendering regression checks

This change keeps the native interface unchanged. Slide backgrounds and moving layers can now be rendered directly into an IOSurface with Metal, rather than creating CPU-drawn CGImages. Transition snapshots reuse an immutable background when possible; GPU compositing handles simple layer stacks, with a fallback for masks or other sublayers. Morph publishes a fresh immutable surface instead of recycling a frame that Core Animation may still be displaying. The display link uses the presentation timestamp and starts animation time on the first available frame after preparing the slide. Font color animation resolves native text wrappers by their layer IDs so repainting reaches the correct objects.

## Running checks on a Mac

After building the engine and converter using the README instructions:

- Build the `qo-probe` executable, then run `QO_SURFACE_TEST=1 QO_PAGES=2 Scripts/probe.sh Tests/fixtures/sample.pptx`. This compares the IOSurface output with the established Metal render and rejects invalid dimensions. Set `QO_PROBE` to the freshly built executable if not using the default release location.
- Build a **debug** app bundle (use `QO_FAST=1` with `Scripts/bundle.sh` and a separate `QO_APP` test destination). Execute its `Contents/MacOS/SwiftOffice --stage-regression /absolute/path/to/Tests/fixtures/sample.pptx`. No presented window or screen recording is needed; the actual Stage is rendered with a Core Animation Metal renderer and tested at deterministic elapsed times.
- Run `Scripts/test-commands.sh` for the command/undo/save-reopen suites. It now exits unsuccessfully for failed assertions and uses only newly generated output files.

The initial offscreen checks on the M4 Mac rendered two sample slide surfaces pixel-identically to the existing Metal snapshot path and exercised transitions 1, 2, 3, 9, 20, 24 and 37 plus Fly In, Wipe, Spin and Font Color. The tests assert that the sampled frames are nonblank and change at the expected moments; they do not certify all animation effects, precise PowerPoint visual parity, or a particular live frame rate. A pre-existing spreadsheet Remove Duplicates assertion is outside this slideshow change.

Remaining work: measure actual display frame pacing on representative complex decks, reduce per-frame CPU display-list generation and synchronous GPU work during Morph/repaint effects, and verify the masked/video fallback and all effect variants.

## Profiling animations and transitions

On a Mac with a **separate debug** app bundle, run
`Scripts/profile-slides.sh "/path/to/SwiftOffice Test.app"`. It first checks
rendered frames, then generates a temporary synthetic deck from the committed
fixture and profiles the real Stage. Setup and frame work report counts, median,
95th percentile and worst wall-clock time. The runner propagates test failures
and does not open a visible window or require screen recording. Fixed-time
offscreen samples do not measure delivered frames, display FPS or visual parity
with Microsoft PowerPoint.

Slide entry now submits groups of up to 16 background/layer surfaces per Metal
command buffer, rather than waiting for the GPU after each surface.
Surfaces are published only after successful completion. Cropping, layer order
and the Core Graphics fallback are unchanged. The surface probe also compares a
combined full and cropped render pixel-for-pixel with separate submissions.

For an opt-in live test, append `--live` to measure actual display-link callback
timing in a small synthetic test window. Append `--capture` instead to additionally
measure the intervals between changed samples captured from **only that window**.
Capture requires existing screen recording permission; the program does not
request it, does not read the desktop or other windows' pixels, and does not
save screenshots. Run these modes only when you are ready for a test window
to appear. Captured sample gaps can also reflect capture throttling, unchanged
pixels or occlusion; do not infer a dropped-display-frame count from them.
