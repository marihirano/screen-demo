# QA report: edge cases

- **Pass 3 (2026-12-14):** `main` at `8ee6ce6`. The only app change since pass 2 is the **None** background.
- **Pass 2 (2026-11-16):** the finished app, `main` at `fa99a8c`. This adds screen recording (area only), the drawn cursor, Style › General / Cursor tabs, the delete-video bin, the new first screen, the area card and window corners.
- **Pass 1 (2026-11-13):** the MVP at `db2ed9c`.

Nothing in the app was changed. Test videos, fake recordings, projects and exports live in a scratch folder outside the repo.

## Pass 3 (2026-12-14)

### Summary

**The None background works.** It was right in every shape (16:9, 1:1, 9:16) with 16:9, 16:10 and ultrawide recordings:
- the recording fills the picture, with no padding, corners or shadow;
- bars are pure black in MP4;
- picking Gradient again brings back your own padding, corners and shadow;
- Reset style goes back to the normal default look;
- the panel is right in light and dark, and at the smallest window.

The app builds, and all **167 built-in checks pass** (up from 161).

**Every open finding from pass 2 is still open.** Nothing new is broken. There are four new things, all small:
- **N8. Zooming with None makes the black bars bigger.** This one needs your call.
- **N9. In crop mode with None, the handles on the preview's edge are cut in half** and can only be grabbed from inside.
- **N10. The Background row is tight** now that it has five choices. Nothing overflows.
- **N11. In GIFs, the black bars are a very dark grey**, not quite black.

**What I'd fix first:**
1. **B1**, zoom slivers on long videos (still the only thing that blocks editing).
2. **N1**, the area card off the screen.
3. **L2 and L3**, zooms on short videos.
4. **N9**, crop handles with None, together with **L4 and N3**, the small-window overlaps (all layout fixes).
5. The quick text fixes: **L6, L7, M1**.
6. Ask Mari about **N8** (zoom bars), **N2** (motion blur) and **N4** (area size units). Fix **N10** and **N11** only if they bother her.

### New findings

**N8. Zooming with None magnifies the black bars.** (Looks wrong; Mari decides.)
- Steps: pick None on a recording whose shape doesn't match the video (for example 16:10 in 16:9). Add a zoom and point it at or near the edge that has a bar.
- What happens: the bar is zoomed along with the picture. A thin bar (5% of the width) becomes 12.5% at 250%. In 9:16 with a wide recording, black stays above and below until the zoom passes the band's height: an ultrawide recording needs about 425%, more than the 400% maximum.
- What should happen: probably, with None, the zoom stops at the edge of the recording so the bars never grow, and they shrink away as you zoom in. With a background, the current behaviour is what Mari asked for (2026-11-12: show padding and background near the edge).
- Screenshot: `qa-screenshots/16-none-zoom-magnifies-bars.png`.
- Likely cause: the zoom is a camera over the whole picture, bars included (`Project/Zoom.swift` `ZoomCamera`, `Render/FrameLayout.swift`).

**N9. In crop mode with None, the crop handles on the preview's edge are half cut off.** (Looks wrong.)
- Steps: pick None, then press Crop. Affected edges are wherever the recording touches the preview's edge: all four for a 16:9 recording in 16:9, top and bottom for 16:10, left and right for ultrawide.
- What happens: only the inner half of the handles and the outline is drawn. Dragging from just outside the edge does nothing, while dragging from just inside works. With a background, both work.
- What should happen: the handles are whole and easy to grab. For example, show the crop view with a small margin even when the background is None.
- Screenshot: `qa-screenshots/17-none-crop-handles-half-cut.png` (the same corner with None and with Gradient).
- Likely cause: `FrameLayout.contentRect` gives crop mode no padding with None, and `Views/ContentView.swift` clips the preview and its handles (`clipShape` after `overlay(PreviewOverlay())`).

**N10. The Background row is tight.** (Minor.)
- What happens: with five choices, each word has about 5 pt either side of it instead of the usual 12 pt, so the grey pill hugs "None", "Gradient" and so on.
- What should happen: fine if Mari likes it. Otherwise wrap to two rows, or show None separately.
- Screenshot: `qa-screenshots/18-background-row-tight.png`.
- Cause: `ChoiceButtons` shares the 266 pt panel width. This is the only row the change to `ChoiceButton` affects.

**N11. GIF black bars are very dark grey.** (Minor.)
- What happens: the bars in a GIF are #040404; in MP4 they are pure black. You would only notice against a pure black page.
- Likely cause: `Export/GIFPalette.swift` rounds every colour to the middle of a small step, so black becomes 4. It affects all colours equally (white becomes 252) and isn't new, but None is the first look with large flat black areas.

### The button rows (every choice row in the app)

`ChoiceButton` can now be narrower than its word plus padding. I measured each button against its word, at 1200 × 780 and 720 × 480:

| Row | Space either side of the word | Result |
|---|---|---|
| Background (5) | about 5 pt | tight, nothing overflows (N10) |
| Clip speed (1×, 2×, 4×, 8×, Custom) | 14 to 16 pt | unchanged |
| Cursor style and Clicks | 26 to 31 pt | unchanged |
| Export: format, size, frame rate | 21 pt or more | unchanged |
| Zoom easing presets | 12 pt | unchanged |

The window size makes no difference, because the side panel and the export window have fixed widths.

### What passed

- **Layouts:** None in all three shapes with 16:9, 16:10 and ultrawide recordings (`qa-screenshots/19-none-shapes.png`).
- **Zoom:** no background colour ever shows; beyond the recording is black.
- **Crop:** a cropped recording with None fills the height, with black either side.
- **Cursor:** at the edges and corners it is clipped to the recording, never drawn on the bars (the same as N7). Click ripples too.
- **GIF:** 480p, 16:9 and 9:16, right size.
- **Switching:** None → Gradient restored padding 20% and corners 40 px. Reset style from None gave the default gradient look.
- **Older findings re-seen:** L4 (Zoom tool over Play at 720 wide), N3 (Cursor tab on a small window) and N5 (pill-shaped export buttons) showed up again in this pass's screenshots.

### Status of earlier findings

B1, L1 to L4, L6, L7, M1 to M6 and N1 to N7 are **still open**. L5 stays fixed. I checked this from the code rather than re-testing each one: since pass 2, only `Project.swift`, `FrameLayout.swift`, `InspectorView.swift`, `Theme.swift` and the checks changed. None of those changes touches what causes the findings: the timeline, window, export window, cursor drawing, zoom, recording and settings files are identical.

### How this was tested

- `scripts/build-app.sh` and `swift run CoreChecks` in this worktree.
- Generated test videos (no real recordings), each with a made-up cursor log that visits the edges and corners. Mari's files were not opened.
- Exported frames through the app's own export code.
- Screenshots from a throwaway copy of the app outside the repo, with extra hooks to set window size, background, panels and crop, and to send mouse drags to the crop handles. Not committed. The app's code on this branch is unchanged.
- **Not tested:** the live preview's picture (it comes out blank in these screenshots; exports use the same renderer), a real mouse, and a real recording.

## Summary (pass 2)

**The new features hold up well.** A 30-minute "recording" with a cursor log (81 000 cursor positions, 900 clicks) behaves just like a plain video:
- saves in 0.1 s and opens in 0.1 s;
- the editor stays at about 165 MB of memory;
- scrubbing and edits stay fast (about 9 ms each);
- the cursor adds almost nothing to each frame's cost.

The cursor follows cuts, 32× clips, crop, zoom and all three shapes correctly, and a still cursor looks crisp. All 161 built-in checks pass (up from 101).

**Nearly every pass-1 finding is still open.** Only the cut-off GIF tip was fixed. The biggest one is still B1: on long videos, a clicked zoom is a sliver you can't resize.

**New in pass 2:**
- **The area card can end up half off the screen.** Draw a small area near a screen edge and the Record Video card hangs off it.
- **A moving cursor looks like a stack of copies.** With the default 50% motion blur, a cursor moving along a curve shows as a fan of 10–15 overlapping outlines, not a soft streak, and the arrow shape is lost. Mari approved the blur on her own recordings, so this needs her eye on a fast sweeping move.
- **On a small window, the Cursor tab hides most of its controls.** Only Style and Size show; "Smoothing" is cut in half by the pinned "Reset cursor style" button.
- **The area size boxes are in points, not pixels.** On a Retina screen, "1280 × 720" records a 2560 × 1440 video.
- **Buttons in the export window became pill-shaped.** This is a side effect of the window-corner fix.
- **In 9:16 with a wide recording, the cursor becomes a speck.**

**What I'd fix first:**
1. B1, the zoom sliver on long videos (still the one thing that blocks editing).
2. The area card off-screen (N1).
3. L2/L3, short-video zooms that never hold.
4. The small-window overlaps (L4, N3).
5. The quick text fixes (L6, L7, M1).
6. Ask Mari about motion blur (N2) and box units (N4).

## Status of pass-1 findings

| # | Finding | Pass 2 |
|---|---|---|
| B1 | Long videos: clicked zoom is a sliver, ends can't be dragged | **Still open** (same: 10 s zoom ≈ 7 pt) |
| L1 | Many cuts: clips lose labels; tiny clips nearly invisible | **Still open** (now "1475s 1×" style labels on the long clip too) |
| L2 | Short videos: clicked zoom never holds at full zoom | **Still open** |
| L3 | Transition slider shows a value the zoom can't use | **Still open** |
| L4 | Smallest window: Zoom tool overlaps Play | **Still open**, and also at 720 pt wide in 16:9, not just 9:16 |
| L5 | GIF tip cut off with "…" | **Fixed**: it wraps to two lines now. It still shows for every GIF, even one frame. |
| L6 | Long durations in seconds ("1800s", "1800 s · about 3593 MB") | **Still open** |
| L7 | Blue-line tag leaves half a ruler label ("28:(") | **Still open** |
| M1 | A clip can be sped up to under one frame ("0s 32×", "1 frames") | **Still open** |
| M2 | Short-video ruler has only 1–2 labels | **Still open** |
| M3 | Odd rounding of clip lengths under 1 s | **Still open** |
| M4 | Technical message for non-video files ("Cannot Open") | **Still open** |
| M5 | Undo stops at 200 steps | **Still open** (by design) |
| M6 | Missing background image exports blank, silently | **Still open** |

Details of each are under "Pass 1 findings" below; steps and causes haven't changed.

## New findings (pass 2)

### Looks wrong

**N1. A small area near a screen edge pushes the Record Video card off the screen.**
- Steps: start a recording and drag a small area (under about 270 × 100 pt) near a corner or edge of the screen.
- What happens: the card is always centred on the area and never kept on the screen. For a 64 × 64 area in the top-left corner, the width box and most of "Record Video" are off the screen, and the card covers the area itself. Return still records.
- What should happen: keep the card on the screen, and for a small area put it beside or below the area instead of on top.
- Screenshot: `qa-screenshots/11-area-card-off-screen.png`.
- Likely cause: `Recording/OverlayWindows.swift`, `placeCard()` centres the card on the area without clamping it to the view's bounds.

**N2. A moving cursor shows as a stack of copies.**
- Steps: a recording where the cursor sweeps in a curve at a normal pace (about 800 pt/s, a quick arc across part of the screen), default cursor settings (Black, 150%, blur 50%). Export, or pause on a moving frame.
- What happens: the cursor is drawn as 10–15 see-through copies fanned along its path. Their outlines are visible as stripes, and the arrow reads as a trapezoid. It's more obvious when the picture is magnified by a crop or zoom, and at 100% blur.
- What should happen: a soft streak with the arrow still recognisable. Compare with a still frame, which looks right.
- Screenshots: `qa-screenshots/13-cursor-still.png` vs `qa-screenshots/14-cursor-moving-copies.png` (same recording, 1080p export, cropped).
- Note: my test cursor is generated, not real. Mari signed off the blur on her recordings, which may move differently. Worth a look on a fast circular move.
- Likely cause: `Render/CursorLayout.swift` `cursorUniforms` (number of copies `samples`, spacing 3% of the cell) and the copy loop in `Render/Shaders.swift` (`drawCursor`). Each copy is a sharp cursor, so a turning path shows separate edges.

**N3. On a small window, the Cursor tab shows only two of its controls.**
- Steps: open a recording made in the app with the window at its smallest (720 × 480) or anything under about 600 pt tall. Open Style › Cursor.
- What happens: the pinned "Reset cursor style" button takes the bottom of a short panel. Only Style and Size are visible, "Smoothing" is cut through by the button, and Motion blur, Clicks and Hide when still need scrolling in a sliver about 50 pt tall. (The Zoom tool also overlaps Play here, as in L4.)
- What should happen: the panel stays usable, for example by letting the Reset button scroll with the panel when space is short, or raising the window's minimum height.
- Screenshot: `qa-screenshots/12-cursor-tab-small-window.png`.
- Likely cause: `Views/InspectorView.swift` / `Views/CursorSection.swift` (pinned bottom button) with `App.swift`'s 720 × 480 minimum.

### Minor

**N4. The area size boxes are in screen points, not video pixels.** On a Retina display, typing 1280 × 720 records a 2560 × 1440 video. The boxes have no unit, so someone aiming for a 1280 × 720 video gets one twice that size. Suggest a small "pt" hint, or showing the video's pixel size under the boxes. Cause: `OverlayWindows.swift` `resize(toWidth:height:)` works in view points.

**N5. Buttons in the export window became pill-shaped.** Cancel and Export… are now fully rounded capsules; before the window-corner fix (relabelling the SDK) they had 6 pt corners like the rest of the app (compare `04-gif-sheet-now-wraps.png` with pass 1). This is probably the system's newer button style. Mari decides whether that's welcome.

**N6. In 9:16, a wide recording's cursor becomes a speck.** The cursor is sized with the recording, so when an ultrawide recording becomes a thin band in 9:16, the cursor shrinks with it to a few pixels (`15-ultrawide-9x16-cursor-speck.png`). Expected from the design. It could be a reason to size the cursor against the finished picture instead, or to suggest a larger size for vertical videos.

**N7. A cursor at the very edge of the recording is cut off by the frame's edge.** When the cursor runs along the bottom edge or leaves the area, only its tip shows, clipped by the video's rounded edge. That's how a cursor on the recording should behave, and it's noted only so it doesn't surprise anyone.

## Pass 1 findings (details; all still open except L5)

### Broken

**B1. On long videos, a click-added zoom is a sliver whose ends can't be dragged.**
- Steps: open a 30-minute recording. Click the empty zoom track. Try to drag either end of the new zoom to make it longer.
- What happens: the zoom is 10 s long (the cap), which is about 7 pt wide on a normal-sized window. It has no "150%" label, and when selected its two grips sit on top of each other. Dragging an end moves the whole zoom instead of resizing it. The hover placeholder is just as thin, with the "+" spilling out of it. So on a long video the only way to get a longer zoom is to drag out a new one on empty track, and an existing one can never be lengthened.
- What should happen: a zoom you add should be big enough to see, label and resize. Options: a minimum on-screen width for zoom blocks, a timeline zoom-in control for long videos, or a length field in the Zoom panel. (CLAUDE.md records Claude's recommendation: a timeline zoom control plus a minimum on-screen width.)
- Measured: 10 s zoom on 30 min = 7 pt; on 20 min = 10 pt. A zoom needs at least 22 pt before its ends can be grabbed, which on a 30-minute video means a zoom of at least ~32 s.
- Screenshot: `qa-screenshots/01-long-video-zoom-slivers.png` (two click-added zooms at 9:00 and 18:00, the placeholder at 13:30, and a 3-minute zoom with a label for comparison).
- Likely cause: `TimelineView.swift`, `zoomHit` only offers end-dragging when a block is wider than 3 × `Settings.timelineZoomEdgeGrab` (21 pt); `ZoomBar` hides the label under 34 pt; `Settings.clickZoomSecondsRange` caps clicks at 10 s; and the timeline always fits the whole video into the window width.

### Looks wrong

**L1. Many cuts on a long video: every clip loses its label, and tiny clips are nearly invisible.** With 60+ cuts on a 30-minute video each clip is about 25–30 pt wide, below the 56 pt needed for a label, so all clips are blank pink bars. A 32× clip or a 0.15 s piece is a 1–2 pt line that's very hard to click. Suggest a shorter label when only part fits, a tooltip, or a timeline zoom. Screenshots: `02-long-video-60-cuts-no-labels.png`, `10-light-mode-60-cuts.png`. Cause: `TimelineView.swift`, `ClipBar` (label only above 56 pt).

**L2. Short videos: a click-added zoom zooms in and straight back out.** On any recording shorter than about 20 s the zoom is 1–2 s, and the default 1 s Smooth transition (in and out) is squeezed to half the zoom, so the picture never rests at full zoom. On a 1 s recording one click covers the whole video. Suggest a longer minimum for click-added zooms or a shorter transition on short zooms. Cause: `Settings.clickZoomSecondsRange` vs the default transition; `ZoomCamera.weight` in `Zoom.swift`.

**L3. The Transition slider shows a value the zoom can't use.** On a 1 s zoom you can pick 3.0 s and the panel says "3.0 s", but only 0.5 s is used, with no hint why. Suggest limiting the slider or adding a note. Screenshot: `07-short-zooms-transition-3s.png` (also shows two back-to-back zooms that read as one block). Cause: `ZoomInspector.swift`, `Zoom.swift`.

**L4. At the smallest window size, the Zoom tool overlaps the Play button.** At 720 pt wide (any shape) the tools / play / time row shrinks below its 420 pt minimum and the Zoom icon sits on the pause/play icon. The side panel is cut short too. Screenshots: `03-smallest-window-overlap.png`, `12-cursor-tab-small-window.png`. Cause: `ContentView.swift` ~line 129 (`rowW = min(geo.size.width, …)`), `App.swift` minimum 720 × 480.

**L5. (Fixed in pass 2.)** The GIF tip used to be cut off; it now wraps (`04-gif-sheet-now-wraps.png`). It still appears for every GIF, even a one-frame one, so it doesn't work as a warning for a 355 MB GIF. Suggest showing it only, and more prominently, when the estimate is large.

**L6. Long durations are written in seconds.** A 30-minute clip is "1800s 1×" on the timeline (`06-1800s-label-and-tag-overlap.png`); the MP4 export summary says "1800 s · about 3593 MB" (`05-mp4-summary-seconds.png`). Suggest minutes ("30:00", "2m 05s") and GB over 1000 MB. Cause: `TimelineView.lengthLabel`, `ExportSheet.swift` lines 96–105.

**L7. The blue line's time tag leaves half a ruler label showing.** Near the end of a long video the tag "29:51.0" sits on the last ruler label and leaves "28:(" beside it (`06-…`, `10-…`). Hide any ruler label the tag overlaps. Cause: `TimelineView.swift` `ruler(width:total:)`.

### Minor

- **M1.** A clip can be sped up to shorter than one frame: a 0.2 s piece at 32× is 0.006 s, labelled "0s 32×", time "0:00.0 / 0:00.0", exports one frame, and the export window says "1 frames" (`08-zero-second-clip.png`). Cause: `TimelineEdits.swift` `setRate`; `ExportSheet.swift` line 96.
- **M2.** Very short videos' ruler shows only "0:00" and "0:01" (`09-short-video-ruler.png`); the smallest step is 1 s (`Settings.timelineRulerSteps`).
- **M3.** A 0.15 s clip shows "0.1s" and its neighbour "0.2s" (`TimelineView.lengthLabel`).
- **M4.** Opening a non-video or truncated file says "Couldn't open "notes.mov". Cannot Open"; suggest "This file isn't a video the app can read." (`EditorModel.open`).
- **M5.** Undo goes back 200 steps (`Settings.undoLimit`), silently dropping older ones.
- **M6.** A moved custom background image exports as a blank background with no message (known limit in CLAUDE.md).

## What passed

**Pass 2 (new features):**
- **Built-in checks:** `swift run CoreChecks`: all 161 pass.
- **Long recording with a cursor log** (30 min, 81 000 positions, 902 clicks, cursor-shape changes):
  - `project.json` is 9.5 MB; saves in 0.13 s and opens in 0.09 s.
  - Working out the smoothed cursor path takes 0.007 s; each frame's cursor takes 0.013 ms.
  - Editor memory is about 165 MB.
  - 200 hovers took about 9 ms each; 100 quick edits about 9 ms each; 50 undos instant.
- **Cursor through edits:** exported a 10 s recording (Retina-scale log) with two cuts, a 32× clip, a 300% zoom into the corner and a crop, in 16:9, 1:1, 9:16 and as a GIF:
  - right size, length and frame count every time;
  - inside the 32× clip the cursor is in the right place for the frame shown;
  - click ripples appear only for clicks that are still in the video;
  - a still cursor is crisp, with the hotspot where expected (`13-cursor-still.png`).
- **Cursor at 400% on a 320 × 240 recording:** large but clean, as expected.
- **Area picker:** the dimmed screen with the drag hint and the area card (size boxes, Record Video, Return hint) draw correctly in light and dark. Size boxes keep the area at least 64 pt and on the display, accept digits only, and ignore empty or absurd numbers (from reading the code; typing needs a person).
- **First screen:** headline, Record Screen… and Choose a File…, no top-bar buttons, drop area up to the top bar.
- **Top bar:** bin, undo, redo, side panel, Export, with room to spare even at the smallest window.
- **Window corners:** measured 26 pt, matching other Mac apps.
- **Style panel tabs:** General / Cursor show only for recordings made in the app. The Cursor tab's controls and the pinned Reset button look right at a normal window height in light and dark.

**Pass 1 (still true; not all re-run):**
- Memory doesn't grow with length (about 175–225 MB for 1 s to 30 min, 4K and ultrawide).
- Ruler on 20–30 min videos counts in clean 2-minute steps.
- Click-added zoom sizes are exactly as designed (10% of the video, at least 1 s, at most 10 s), fitting before the end.
- Splits near the ends are refused within 0.1 s; the last clip can't be deleted.
- Back-to-back zooms zoom out fully between them.
- Save/reopen of a 30-minute project with 81 clips and 30 zooms is identical.
- Unicode and very long names work.
- A moved source is found again; a deleted source gives a clear message.
- 24 exports of odd sources in all three shapes were correct, and the file with audio exported silent.
- A 0.2 s result exports correctly.
- Cancelling an export stops it and leaves no half-written file.
- The GIF estimate appears in under half a second and was within 15% on a 20-minute GIF.
- 30-minute MP4 1080p 60 fps: 8 min 27 s, correct, peak about 280 MB.

**Long export with the cursor (pass 2):** the 30-minute recording with its cursor log, exported as MP4 1080p 60 fps, took **8 min 29 s**, against 8 min 27 s without a cursor in pass 1. The result was correct: 30:00.000, 108 000 frames, 461 MB, hardware encoder. So drawing the cursor costs essentially nothing at export.

## Needs Mari to try by hand

1. **A real recording, end to end** (I can't record: this terminal has no screen-recording permission):
   - draw an area, type a size, press Tab and Return, record, pause, delete with the bin, Stop;
   - draw a tiny area near a corner and see where the card lands (N1).
2. **Motion blur on a fast sweeping move (N2).** Record yourself circling the pointer quickly, then look at the export frame by frame. Does it read as an arrow?
3. **Scrubbing feel on a long real recording.** Real recordings have keyframes further apart than my test videos.
4. **Dragging a zoom on a 30-minute video (B1)** and clicking tiny clips (L1).
5. **The Cursor tab on a small window (N3):** shrink the window and try to reach Clicks and Hide when still.
6. **Very large windows / external displays**, and the export window's pill buttons (N5).
7. **The delete-video bin:** confirm it trashes a recording made in the app (video and project) but only the project for an imported video. I didn't click it, to avoid moving files to the Trash.

## What wasn't tested

- **Real screen recording, the countdown, pause, global shortcut, permission prompts and the recording control's live behaviour** (no permission here). The fake recordings use generated cursor logs on test videos.
- **Real mouse and keyboard input:** clicks, drags, typing into the area boxes, Tab between boxes. Edits were driven through the app's own functions in a scratch copy.
- **The delete-video bin's file handling** (it moves files to the Trash).
- Odd pixel sizes like 1001 × 777 (the test encoder needs even sizes; 1000 × 776 was used), rotated phone videos, HDR, ProRes.
- Very large windows and multiple displays for the editor window.
- Autosave and crash recovery (not built).

## How this was tested

- Built `scripts/build-app.sh` in this worktree and ran `swift run CoreChecks`.
- Test videos (1 s to 30 min, odd sizes, 4K 60, audio, variable frame rate) came from a small Swift generator: each frame shows its own timecode and a moving square.
- For pass 2, six "recordings made in the app" were made by adding a generated cursor log to test videos:
  - a 4-second cycle of a loop, a fast jump, a pause and a run off the edge;
  - clicks every 3 s and cursor-shape changes;
  - Retina and non-Retina scale.
- For screenshots, a scratch copy of the app (outside the repo) applied a list of edits (cuts, speed, zooms, selections, window size, shape, tab, light/dark, area position) and logged memory and timing. Exports, save/reopen and timings used a small probe program calling the app's own code. Neither is committed; the app's code on this branch is unchanged.
