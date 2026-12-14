# Build plan

The feature decisions are in [FEATURES.md](FEATURES.md). This file is the order of work.

**How we work:** Claude builds each milestone, then runs it and checks it with screenshots. Mari opens the app, tries it, and says what looks or feels off. A milestone is done when Mari is happy with it.

## Technical decisions

- **Native Mac app in Swift.** SwiftUI for the interface, AVFoundation for video, Metal for rendering.
- **Built without Xcode for the MVP,** using Swift Package Manager from the command line. A small script packages the build into a `.app` you can double-click. Xcode is needed from phase 2, for screen recording permission and app signing.
- **Metal shaders are compiled when the app starts.** Without Xcode there's no shader compiler on this Mac. The app compiles them at launch instead, with no visible difference.
- **Runs on macOS 14 (Sonoma) and later,** on Apple silicon.
- **One renderer for preview and export,** so what you see while editing is exactly what you get.
- **The output size is a setting from day one,** so other aspect ratios (Maybe) stay cheap to add later.
- **Project file:** a folder package holding `project.json` (the edits: cuts, speed, zooms, style, export settings) and a reference to the source video. It has an empty `cursor` slot for phase 2.
- **No sound in v1.** Imported videos play and export silently. The timeline model has room for audio tracks later. Sound arrives in phase 3 (C1).

## MVP: edit imported recordings

Each milestone ends with something Mari can open and try.

### M1: Open, play, export
The whole pipeline, end to end, as plainly as possible.
- App window with a preview area and play and pause controls
- Import a video by drag and drop, or with File › Open
- Play it in the preview through the Metal renderer
- Export it as MP4 (1080p) through the hardware encoder, with a progress bar
- Save and reopen a project

**Try it:** drop in a screen recording, play it, export it, then open the MP4.

### M2: Frame and style
- Backgrounds: built-in wallpapers, gradients, solid colors, your own image
- Padding, rounded corners and a drop shadow
- An inspector panel on the side with these controls, updating the preview live

**Try it:** this is the first "looks like Screen Studio" moment. Expect feedback rounds on the default look.

### M3: Timeline
- Timeline under the preview: a clip track and an (empty) zoom track, a gray playhead and a blue hover/edit line that the preview follows (no thumbnails, per Mari's 2026-11-12 design)
- Split clips with the scissors tool (click scissors, then click the timeline); click a clip to set its speed or delete it in the side panel (trimming = split + delete the end clip)
- Speed up clips (2×, 4×, 8×, or custom)
- Undo and redo for every edit

**Try it:** edit a real recording down to its good parts.

### M4: Crop and zoom
- Crop with handles on the preview
- Zoom segments on a track in the timeline: add, move, resize, delete
- Choose where each zoom points and how far it goes
- Spring-like easing in and out, with a few presets plus fine-tuning

**Try it:** the most "feel" work in the MVP. Expect several rounds on easing and timing.

### M5: Export options and polish
- MP4 at 720p, 1080p or 4K; 30 or 60 fps
- GIF up to 1080p, with a good color palette and a file size estimate
- Check that preview and export stay smooth with long or 4K recordings
- App icon, menus, keyboard shortcuts, empty states

**Try it:** use it for a real video you'd post.

## Between the MVP and phase 2

### Light mode (built 2026-11-13, waiting for Mari's review)
- Light colours for every part of the interface; the video and its preview don't change
- Appearance setting: System (default), Light or Dark, in View › Appearance

**Try it:** switch modes in the View menu, and change the Mac's own appearance with System selected.

### Video shape
- Export 16:9, 1:1 and 9:16 from one recording (the output size is already a setting, so this is mostly layout and preview work)

**Try it:** pick each shape and check the framing, zooms and crop still look right.

## Phase 2: record in the app

Before starting: install Xcode (free, from the App Store).

- **P1. Capture (built 2026-11-13, waiting for Mari's review):** record a display, window or area; countdown; global shortcut (⌥⇧⌘R); pause and resume; hide desktop icons; save the cursor and click log into the project's cursor slot

  **Try it:** File › New Recording…, allow screen recording, record a minute of real work with clicks and typing, pause once, stop with ⌥⇧⌘R. The recording should open in the editor with no system pointer in the video.
- **P2. Cursor (built 2026-11-14, waiting for Mari's review):** draw the cursor from the log: smoothing, size, style, sharp cursor images, motion blur, click effects, idle hide

  **Try it:** open one of your recordings (or make a new one with clicks, typing and fast moves). In the Style panel, open the Cursor tab and try each style, size, smoothing, motion blur, click effect and "Hide when still". Add a cut, a 4× clip, a crop and a zoom and check the cursor stays on the right spot; then export.
- **P3. Tuning (signed off 2026-11-16):** rounds on real recordings until capture and the cursor feel right. Fixed the Stop click's stray ripple and full-screen window recordings; shortened the motion blur on fast moves.

Auto-zoom is dropped (Never, 2026-11-13). Cursor data is still recorded, because the cursor features need it.

## Phase 3: camera and voice (planned 2026-12-09)

Loom-style recording: your face in a bubble and your voice over the screen. Mari moved three features to Now on 2026-12-09: record the webcam, record the microphone and Mac system sound, and the webcam bubble. Layouts, layout transitions, volume per track and smart framing stay Future.

**How it fits the app:** the camera is recorded as its own video file next to the screen recording, not burned into it. The bubble is drawn by the same renderer as the frame and cursor, so it can still be moved, resized or hidden after recording, and it follows cuts and speed for free. Sound is recorded as tracks in the screen recording's file.

- **C1. Sound** (the biggest piece; the app has no sound anywhere yet) — **built 2026-12-14 and merged into main, for Mari to try**
  - Record the microphone and, optionally, Mac system sound, in sync with the screen, with pauses cut out of both
  - Imported videos that already have sound now play and export with it too
  - Sound in the preview, also while skimming the timeline (muted while skimming, Claude's call)
  - Sound follows edits: cut clips cut the sound; sped-up clips keep the voice's pitch (no chipmunk); a short fade at each cut so there's no click
  - MP4 export with sound (AAC). GIFs stay silent
  - A sound wave drawn inside the clip bars, so you can see where you talk and cut the silences
  - A mute switch per track (microphone / system sound) in the clip or style panel; full per-track volume stays Future

  **Try it:** record a minute talking over your screen, cut out a pause, speed up a part, and export. The voice should stay in sync and sound natural.

- **C2. Camera recording** — **built and signed off 2026-12-14** (also fixed QA's N1; the live bubble has no ring, Mari)
  - Camera and microphone choices on the recording card (next to Record Video): which camera, which microphone, each with an off option; remembered between takes
  - macOS's camera and microphone permission prompts, with the same kind of help window as screen recording
  - A live camera bubble on screen while you record (draggable), so you can see yourself. It's left out of the screen recording, because the editor draws the real one
  - The camera recorded as a second file in the project, on the same clock as the screen (pause included)

  **Try it:** record with the camera on, pause once, stop. The project should open with the camera file beside the recording.

- **C3. Camera bubble in the editor** — **built 2026-12-14 on its own branch, for Mari to try**
  - A **Camera** tab in the Style panel (next to General / Cursor; only for recordings with a camera): shape (circle / rounded square), size, corner position, border, shadow, mirror, show / hide
  - Drag the bubble on the preview to move it; it snaps to the corners
  - The bubble stays put while the screen zooms (it sits above the zoom camera), and it works in 16:9, 1:1 and 9:16
  - Preview and export draw it with the same renderer, so they match

  **Try it:** open a camera recording, try each shape and corner, add a zoom and a cut, switch to 9:16, export.

- **C4. Tuning:** rounds on real recordings until sound and camera feel right (sync, default bubble size and place, camera quality in low light).

**Risks:** keeping sound and two videos in sync across pauses, cuts and speed changes; speed changes on sound (pitch, clicks at cuts); the camera's own picture size and frame rate differ from the screen's; macOS 14 can't record the microphone through screen capture, so the microphone is recorded separately and lined up by time.

**Open questions for Mari** (Claude's defaults in brackets): system sound on or off by default [off, to avoid notification pings]; bubble default [circle, bottom-left, about 20% of the picture's shorter side]; mirror the camera [on, like a mirror]; a mockup of the recording card with the camera and microphone choices, before C2.

## Later: share links (Future, approach chosen 2026-12-14)

Not scheduled; after phase 3 at the earliest. Mari chose **option 2, our own simple link page** (about 1–2 milestones):
- After an export, "Copy link" uploads the MP4 to cloud storage (likely Cloudflare, which Mari already uses) and copies a link like `yourdomain/v/abc123`
- A small web page of our own plays the video at that link
- A list of shared videos in the app, with "Delete link"
- Private links (password or expiry date) as a small add-on
- Mari creates the cloud account; Claude wires it up. A few dollars a month at personal scale

Not included: uploading while recording, view counts, comments, team accounts (a full Loom-style service).

## Next step

The MVP, light mode and video shape are done. **P1 Capture is signed off (2026-11-14)** after Mari's real recordings and two feedback rounds. **P2 Cursor is signed off (2026-11-14).** **P3 Tuning is signed off (2026-11-16), so phase 2 is done.** Next: re-run the edge-case QA on the finished app (report on branch `claude/qa-edge-cases-7a3ac3`) and fix everything it finds. Then phase 3, camera and voice (C1–C4 above), starting with C1 Sound.
