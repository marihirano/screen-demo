# Features: decisions and build effort

Mari sorted all 78 Screen Studio features (version 4.1, November 2026) on the [Feature triage](https://claude.ai/artifact/ALXf7BAygL8xHEsJv6Gyy7) page (source: `feature-triage.html`). The page is the source of truth. This file is a copy of it, last synced on 2026-11-10; auto-zoom (now Never) and video shape (now Now) were changed on 2026-11-13 and copied here by hand. Features Mari added later, which aren't among the 78, are listed under "Added after the triage" and aren't in the counts below.

| Now | Future | Maybe | Never |
|---|---|---|---|
| 30 | 16 | 6 | 26 |

**What v1 is:** a native Mac app, written in Swift. It edits screen recordings and makes them look polished with zooms, a styled frame and (in phase 2) a smooth styled cursor. It exports MP4 and GIF quickly. There's no sound or camera in v1; camera and voice come in phase 3 (moved to Now on 2026-12-09). Claude builds it, and Mari reviews how it looks and feels.

---

## Now, in two phases (locked 2026-11-10)

### MVP: edit imported recordings (13)

Drop in a video you already have, from macOS's built-in recorder or anything else, and make it look good. No screen recording permission is needed.

**Import**
- Import an existing video and edit it

**Timeline editing**
- Trim the start and end
- Cut out sections from the middle
- Speed up sections
- Crop the recording to the part that matters
- Undo and redo

**Zoom**
- Add, move and edit zooms by hand on the timeline
- Smooth, spring-like zoom animation

**Frame and style**
- Background: wallpapers, gradients, solid colors, custom images
- Padding, rounded corners and a drop shadow

**Export**
- MP4 at 720p, 1080p or 4K, up to 60 fps
- GIF, up to 1080p
- Hardware-accelerated encoding on Apple silicon

### Phase 2: record in the app (13)

The app records the screen itself, so it knows exactly where the cursor was and when you clicked. That unlocks the signature look. Install Xcode before this phase starts.

**Recording**
- Record the full display, one window or a custom area
- Track the cursor and clicks as data, separate from the video
- Countdown before recording starts
- Global shortcut to start and stop
- Pause and resume within one take
- Hide desktop icons while recording

**Cursor**
- Smoothed cursor paths
- Change cursor size after recording
- High-resolution cursor that stays sharp when large
- Change cursor style after recording
- Motion blur on fast movement
- Click effects (circle or ripple)
- Hide the cursor when it's idle

### Video shape (1, moved up from Maybe on 2026-11-13)

Built after light mode and before phase 2.
- Export 16:9, 1:1 and 9:16 from one recording

### Phase 3: camera and voice (3, moved up from Future on 2026-12-09)

Loom-style: your face in a bubble and your voice over the screen. Milestones C1–C4 in PLAN.md.
- Record the webcam at the same time
- Record the microphone and Mac system sound
- Webcam bubble over the screen recording

### Added after the triage (not on the triage page)

- **No background (2026-11-17, Mari; built the same day):** a "None" background choice. The recording fills the whole picture, with no padding, rounded corners or shadow. Zoom, crop and the cursor work as usual. When the recording's shape doesn't match the video shape (a wide recording in 9:16), black bars fill the rest (Mari's choice). A see-through background in the exported file was considered and is not part of this.

**Built in from day one:** the project file has an empty slot for cursor data. The MVP never shows or uses it. Phase 2 fills it for recordings made in the app, and the cursor controls appear only then. Imported videos never get them.

## Future (19)

- Editing: speed up typing automatically, edit by transcript, remove filler words
- Zoom: smart framing around the webcam, loupe zoom
- Cursor: show keyboard shortcuts on screen
- Style: inset controls
- Camera: layouts, animated layout transitions
- Audio: volume for each track
- Privacy: blur sensitive information, spotlight
- Sharing: shareable links, private links (approach chosen 2026-12-14: our own simple link page, see PLAN.md › Later)
- Roadmap: MCP server, annotations

## Maybe (6)

- Autosave with crash recovery
- Command menu (⌘K)
- Return the cursor to its start position, for looping videos
- Upscaling for sharp close-ups
- Copy the export to the clipboard
- Process on the Mac, with cloud features opt-in

## Never (26)

- Zoom: automatic zoom on clicks and typing (dropped 2026-11-13)
- Recording: speaker notes, one-click window resize, iPhone and iPad over USB
- Style: Unsplash backgrounds, reel mode, device frames, style presets
- Camera: background cutout, hide on silence, face tracking, color grading
- Audio: voice cleanup, podcast mode, click sounds, background music, AI voiceover
- Captions: transcription, caption styles, caption placement, .srt export
- Export: ProRes
- Sharing: viewer comments, view counts, shared projects, shared presets

---

## Build effort for Now

Native Mac app: Swift and SwiftUI for the interface, AVFoundation to read and encode video, Metal to render, ScreenCaptureKit to capture (phase 2).

Claude writes, builds and checks the code. Mari tries each milestone and gives feedback on look and feel. Progress is measured in milestones Mari can open and try, not weeks. The detailed milestones are in [PLAN.md](PLAN.md).

The work comes in 7 building blocks. The sizes show their share of the total.

| Building block | Phase | Size |
|---|---|---|
| **App foundation:** app shell, project file format (with the empty cursor slot), settings | MVP | M |
| **Renderer:** one Metal pipeline that draws a frame: crop → zoom → frame and background, with room for the cursor. Preview and export both use it | MVP | L |
| **Timeline editor:** trim, cut, speed, zoom track, undo and redo | MVP | L |
| **Zoom, manual:** zoom segments and spring easing | MVP | M |
| **Export and import:** MP4 through the hardware encoder, GIF with a good color palette, progress, importing a video | MVP | M |
| **Capture:** area and window picker, countdown, shortcut, pause and resume, hide desktop icons, cursor and click log | Phase 2 | M–L |
| **Cursor:** smoothing, size, style, sharp cursor images, motion blur, clicks, idle hide | Phase 2 | L |

The MVP is about 55–60% of the total work, because the renderer, timeline and export are the biggest blocks.

### Hardest parts (the risks)

1. **Making the cursor feel good.** Smoothing, motion blur and click effects take rounds of trying on real recordings. (Auto-zoom, the other big feel risk, was dropped on 2026-11-13.)
2. **Smooth preview while editing.** Drawing all the effects live at 4K, 60 fps without stutter. That's why the renderer is one Metal pipeline from the start.
3. **The timeline UI.** Dragging, snapping, speed sections and zoom segments on one track is the most UI-heavy part of the app.
4. **Coordinates.** Cursor positions are recorded in screen points across Retina and non-Retina displays, then must line up after cropping, zooming and speed changes. It's easy to get subtly wrong.

### Things to know about these picks

- **Imported videos won't get cursor effects.** They have no cursor data. That's why the MVP has none of these features, and why phase 2 records in the app.
- **No sound in v1.** Recording audio moved to Now on 2026-12-09 (phase 3). That keeps v1 much simpler, with no audio and video sync and no audio while speeding up. The timeline should still be built with room for audio tracks, so adding them later doesn't mean a rewrite.
- **Edit by transcript and remove filler words are Future, but transcription is Never.** Both features need a transcript of the audio, though not on-screen captions. If they move to Now, transcription comes with them, without caption styling.
- **Autosave is Maybe, but consider it for Now.** Writing the recording in small pieces as it goes costs little when building capture in phase 2, and it means a crash doesn't lose the take.
- **Multiple aspect ratios is Now (2026-11-13).** The renderer takes the output size as a setting, so adding 9:16 and 1:1 is mostly layout and preview work.
