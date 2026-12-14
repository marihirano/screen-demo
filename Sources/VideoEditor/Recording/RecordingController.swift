import AppKit
import AVFoundation
import EditorCore
import ScreenCaptureKit
import SwiftUI

/// Runs a recording from start to finish: the Record window's choices, the permission, the countdown,
/// the capture and cursor log, the floating control, and opening the result in the editor.
@MainActor
final class RecordingController: ObservableObject {
    static let shared = RecordingController()

    enum Phase: Equatable { case idle, countdown(Int), recording, paused, finishing }
    enum Kind: String, CaseIterable { case display, window, area }

    struct DisplayChoice: Identifiable, Hashable { let id: CGDirectDisplayID; let name: String; let pixels: String }
    struct WindowChoice: Identifiable, Hashable { let id: CGWindowID; let app: String; let title: String; let pid: pid_t; let size: String }

    @Published private(set) var phase: Phase = .idle
    /// Seconds recorded so far (pauses not counted), for the timer.
    @Published private(set) var elapsed: Double = 0
    @Published var setupShown = false
    @Published private(set) var hasPermission = ScreenRecordingPermission.isGranted

    // The Record window's choices. Kind, display and "hide icons" are remembered between launches.
    // Only areas are offered now (Mari, 2026-11-16); the other kinds stay in the engine but nothing chooses them.
    @Published var kind: Kind = .area
    @Published var displayID: CGDirectDisplayID = CGMainDisplayID()
    @Published var windowID: CGWindowID?
    @Published var area: (display: CGDirectDisplayID, rect: CGRect)?
    @Published var hideDesktopIcons: Bool = UserDefaults.standard.object(forKey: "hideDesktopIcons") as? Bool ?? Settings.defaultHideDesktopIcons {
        didSet { UserDefaults.standard.set(hideDesktopIcons, forKey: "hideDesktopIcons") }
    }
    /// Sound (C1), on the area card; remembered between takes.
    @Published var recordMicrophone: Bool = UserDefaults.standard.object(forKey: "recordMicrophone") as? Bool ?? Settings.defaultRecordMicrophone {
        didSet {
            UserDefaults.standard.set(recordMicrophone, forKey: "recordMicrophone")
            if recordMicrophone && MicrophonePermission.notAsked { Task { _ = await MicrophonePermission.request() } }
        }
    }
    @Published var recordSystemSound: Bool = UserDefaults.standard.object(forKey: "recordSystemSound") as? Bool ?? Settings.defaultRecordSystemSound {
        didSet { UserDefaults.standard.set(recordSystemSound, forKey: "recordSystemSound") }
    }
    /// Which microphone (C2): nil = the Mac's default input. Only offered when there's more than one.
    @Published var microphoneID: String? = UserDefaults.standard.string(forKey: "microphoneID") {
        didSet { if Self.debugDevices == nil { UserDefaults.standard.set(microphoneID, forKey: "microphoneID") } }
    }
    /// Which camera (C2): nil = no camera (the default). Remembered between takes; a camera that isn't
    /// connected now counts as off but stays remembered for when it's back.
    @Published var cameraID: String? = UserDefaults.standard.string(forKey: "cameraID") {
        didSet { if Self.debugDevices == nil { UserDefaults.standard.set(cameraID, forKey: "cameraID") } }   // snapshots don't save
    }
    @Published private(set) var cameras: [CaptureDeviceChoice] = []
    @Published private(set) var microphones: [CaptureDeviceChoice] = []
    /// The permission help shows the camera's help instead of the screen recording's.
    @Published var showsCameraHelp = false
    @Published private(set) var displays: [DisplayChoice] = []
    @Published private(set) var windows: [WindowChoice] = []

    private var recorder: ScreenRecorder?
    private var log: CursorLogBuilder?
    private var watcher: CursorWatcher?
    private var countdown: CountdownOverlay?
    private var countdownTask: Task<Void, Never>?
    private var skipRequested = false
    private var panel: RecordingControlPanel?
    private var highlight: RecordingHighlight?
    private var camera: CameraRecorder?
    private var bubble: CameraBubble?
    private var deviceObservers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var hiddenWindows: [NSWindow] = []
    private let picker = AreaPicker()
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.hotKeyPressed() }

    var isBusy: Bool { phase != .idle || pickingArea }
    /// The area picker is up (the editor is hidden then, so the app mustn't quit).
    private var pickingArea = false
    /// Editor windows the area picker already hid, handed to the recording to bring back afterwards.
    private var alreadyHidden: [NSWindow]?

    func registerHotKey() { hotKey.register() }

    // MARK: The Record window

    /// File › New Recording / the empty window's Record button.
    /// With permission it goes straight to the dimmed screens to drag an area; without, it shows the permission help.
    func showSetup() {
        guard !isBusy else { return }
        refreshPermission()
        guard hasPermission else { showsCameraHelp = false; setupShown = true; return }
        refreshDevices()
        // The microphone and camera questions come first (only the very first time), so they don't land on the
        // dimmed screens or the countdown. A camera that macOS refuses shows its help instead of the screens.
        let askMic = recordMicrophone && MicrophonePermission.notAsked && !debugAssumePermission
        let askCamera = chosenCamera != nil && CameraPermission.notAsked && !debugAssumePermission
        guard askMic || askCamera || cameraRefused else { pickArea(); return }
        Task {
            if askMic { _ = await MicrophonePermission.request() }
            if askCamera { _ = await CameraPermission.request() }
            if cameraRefused { showCameraHelp() } else { pickArea() }
        }
    }

    // MARK: Camera and microphone (C2)

    /// The chosen camera, if it's connected now.
    var chosenCamera: CaptureDeviceChoice? { cameras.first { $0.id == cameraID } }
    /// The chosen microphone, or the Mac's default input.
    var chosenMicrophone: CaptureDeviceChoice? {
        microphones.first { $0.id == microphoneID } ?? microphones.first { $0.id == CaptureDevices.defaultMicrophoneID } ?? microphones.first
    }
    /// A camera is chosen but macOS said no.
    private var cameraRefused: Bool { chosenCamera != nil && !CameraPermission.isGranted && !CameraPermission.notAsked && !debugAssumePermission }

    /// Reads the connected cameras and microphones (and again whenever one is plugged in or out).
    func refreshDevices() {
        if let fake = Self.debugDevices { cameras = fake.cameras; microphones = fake.mics; return }
        cameras = CaptureDevices.cameras()
        microphones = CaptureDevices.microphones()
        guard deviceObservers.isEmpty else { return }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            deviceObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshDevices() }
            })
        }
    }

    /// The area card's camera menu. Asks macOS the first time; if it's refused, the dimmed screens close and the
    /// camera help appears (with "Record Without Camera").
    func chooseCamera(_ id: String?) {
        cameraID = id
        guard id != nil, !debugAssumePermission else { return }
        Task {
            if CameraPermission.notAsked { _ = await CameraPermission.request() }
            if !CameraPermission.isGranted { picker.cancel(); showCameraHelp() }
        }
    }

    /// The area card's microphone menu: a microphone (switches it on) or nil to switch it off.
    func chooseMicrophone(_ id: String?) {
        if let id { microphoneID = id; recordMicrophone = true } else { recordMicrophone = false }
    }

    private func showCameraHelp() { showsCameraHelp = true; setupShown = true }

    /// Camera help: carry on without the camera.
    func recordWithoutCamera() { cameraID = nil; showsCameraHelp = false; setupShown = false; pickArea() }

    /// Debug snapshot only: `VET_SNAPSHOT_DEVICES=1` shows two made-up cameras and microphones, with a camera chosen.
    static let debugDevices: (cameras: [CaptureDeviceChoice], mics: [CaptureDeviceChoice])? =
        ProcessInfo.processInfo.environment["VET_SNAPSHOT_DEVICES"] == nil ? nil : (
            [CaptureDeviceChoice(id: "cam1", name: "FaceTime HD Camera"), CaptureDeviceChoice(id: "cam2", name: "Mari's iPhone Camera")],
            [CaptureDeviceChoice(id: "mic1", name: "MacBook Pro Microphone"), CaptureDeviceChoice(id: "mic2", name: "Studio Display Microphone")])

    func refreshPermission() { hasPermission = ScreenRecordingPermission.isGranted || debugAssumePermission }
    /// Debug snapshot only: show the options as if the permission were granted.
    var debugAssumePermission = ProcessInfo.processInfo.environment["VET_SNAPSHOT_RECORD_ALLOWED"] != nil

    /// Asks macOS for the permission (its own dialog appears the first time), then opens System Settings.
    func requestPermission() {
        if ScreenRecordingPermission.request() { hasPermission = true; Task { await loadSources() }; return }
        NSWorkspace.shared.open(ScreenRecordingPermission.settingsURL)
    }

    func loadSources() async {
        displays = NSScreen.screens.map { s in
            let px = "\(Int(s.frame.width * s.backingScaleFactor)) × \(Int(s.frame.height * s.backingScaleFactor))"
            return DisplayChoice(id: s.displayID, name: s.localizedName, pixels: px)
        }
        if !displays.contains(where: { $0.id == displayID }) { displayID = displays.first?.id ?? CGMainDisplayID() }
        guard hasPermission, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
        let me = getpid()
        windows = content.windows.compactMap { w in
            let frame = ScreenRecorder.liveBounds(ofWindow: w.windowID) ?? w.frame
            guard let app = w.owningApplication, app.processID != me, w.windowLayer == 0, w.isOnScreen,
                  frame.width >= 80, frame.height >= 60 else { return nil }
            let title = (w.title ?? "").trimmingCharacters(in: .whitespaces)
            return WindowChoice(id: w.windowID, app: app.applicationName, title: title, pid: app.processID,
                                size: "\(Int(frame.width)) × \(Int(frame.height))")
        }
        if let id = windowID, !windows.contains(where: { $0.id == id }) { windowID = nil }
        if windowID == nil { windowID = windows.first?.id }
    }

    /// Area: hides the editor, lets the person drag a rectangle, then brings it back.
    func pickArea() {
        setupShown = false
        refreshDevices()
        let shown = visibleMainWindows()
        shown.forEach { $0.orderOut(nil) }
        pickingArea = true
        picker.run { [weak self] result in
            guard let self else { return }
            pickingArea = false
            guard let result else {                       // Esc: back to the editor
                shown.forEach { $0.makeKeyAndOrderFront(nil) }
                return
            }
            // Straight into recording (Mari): no trip back to the Record window.
            area = (result.0, result.1); kind = .area
            alreadyHidden = shown
            start()
            if phase == .idle { alreadyHidden = nil; shown.forEach { $0.makeKeyAndOrderFront(nil) } }
        }
    }

    var canStart: Bool {
        guard hasPermission else { return false }
        switch kind {
        case .display: return true
        case .window: return windowID != nil
        case .area: return area != nil
        }
    }

    // MARK: Starting

    /// The global shortcut: starts a recording with the last choices, stops one, or cancels a countdown.
    func hotKeyPressed() {
        switch phase {
        case .idle:
            refreshPermission()
            if !hasPermission || area == nil {
                NSApp.activate(ignoringOtherApps: true); showSetup(); return
            }
            start()
        case .countdown: cancel()
        case .recording, .paused: stop()
        case .finishing: break
        }
    }

    /// "Start Recording": counts down, then records.
    func start() {
        refreshPermission()
        guard phase == .idle, canStart else { if !hasPermission { showSetup() }; return }
        guard EditorModel.shared.confirmDiscardChanges() else { return }
        setupShown = false
        if cameras.isEmpty && cameraID != nil { refreshDevices() }   // the shortcut can start without the picker

        let target: CaptureTarget
        let name: String
        var screen = NSScreen.with(displayID: displayID) ?? NSScreen.main
        switch kind {
        case .display:
            target = .display(displayID)
            name = displays.first { $0.id == displayID }?.name ?? "Display"
        case .window:
            guard let id = windowID else { return }
            target = .window(id)
            let w = windows.first { $0.id == id }
            name = [w?.app, w?.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
            if let w { NSRunningApplication(processIdentifier: w.pid)?.activate() }
        case .area:
            guard let a = area else { return }
            target = .area(a.display, a.rect)
            name = "Area"
            screen = NSScreen.with(displayID: a.display) ?? screen
        }


        let url: URL
        do { url = try Self.newRecordingURL() } catch { fail(error); return }
        let recorder = ScreenRecorder(fileURL: url)
        recorder.onUnexpectedStop = { [weak self] _ in
            Task { @MainActor in self?.stop() }   // e.g. the recorded window closed: keep what was recorded
        }
        self.recorder = recorder

        // Show what's being recorded before the stream is set up, so these windows are left out of it too.
        let highlight = RecordingHighlight()
        switch kind {
        case .area: if let a = area, let s = NSScreen.with(displayID: a.display) { highlight.showArea(a.rect, on: s) }
        case .window:
            if let id = windowID {
                highlight.showWindow(id)
                if let f = RecordingHighlight.appKitFrame(of: id) {
                    screen = NSScreen.screens.first { $0.frame.intersects(f) && $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) } ?? screen
                }
            }
        case .display: break
        }
        self.highlight = highlight

        let panel = RecordingControlPanel(controller: self)
        if kind == .area, let a = area, let s = NSScreen.with(displayID: a.display) {
            // Right under the area, centred (Mari).
            let f = s.frame
            panel.show(below: NSRect(x: f.minX + a.rect.minX, y: f.maxY - a.rect.maxY, width: a.rect.width, height: a.rect.height), on: s)
        } else {
            panel.show(on: screen)
        }
        self.panel = panel

        // The camera (C2): its file goes inside the project package; the live bubble is shown now, before the
        // stream is set up, so it's left out of the screen recording like the app's other windows.
        let camera = chosenCamera.flatMap { cam -> CameraRecorder? in
            let package = url.deletingPathExtension().appendingPathExtension(Settings.projectExtension)
            try? FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            return CameraRecorder(deviceID: cam.id, fileURL: package.appendingPathComponent(Settings.cameraFileName),
                                  clock: { [weak recorder] in recorder?.clock ?? CaptureClock() })
        }
        self.camera = camera
        if let camera, let s = screen {
            let bubble = CameraBubble(session: camera.session)
            bubble.show(on: s)
            self.bubble = bubble
        }

        let seconds = Settings.recordingCountdownSeconds
        phase = .countdown(seconds)   // set before hiding the editor, so the app doesn't quit with no window showing
        skipRequested = false
        // Out of the way: this app's windows aren't recorded anyway, but they'd cover what is.
        hiddenWindows = (alreadyHidden ?? []) + visibleMainWindows()
        alreadyHidden = nil
        hiddenWindows.forEach { $0.orderOut(nil) }
        let overlay = CountdownOverlay()
        if seconds > 0, let screen {
            overlay.show(on: screen, from: seconds, skip: { [weak self] in self?.skipRequested = true },
                         cancel: { [weak self] in self?.cancel() })
        }
        countdown = overlay

        countdownTask = Task { [weak self] in
            do {
                // Getting the stream ready runs during the countdown (the overlay and control are this app's, so not recorded).
                // The camera starts at the same time, so the bubble is live during the countdown.
                let cameraStart = Task.detached { await camera?.start() }
                let prep = try await recorder.prepare(target: target, hideDesktopIcons: self?.hideDesktopIcons ?? true,
                                                      excludingWindowsOf: getpid(), name: name,
                                                      microphone: self?.recordMicrophone ?? false,
                                                      microphoneID: self?.microphoneID,
                                                      systemSound: self?.recordSystemSound ?? false)
                await cameraStart.value
                countdown: for n in stride(from: seconds, to: 0, by: -1) {
                    self?.phase = .countdown(n); overlay.set(n)
                    for _ in 0..<20 {                                   // 1 s in small steps, so Skip is instant
                        if self?.skipRequested ?? false { break countdown }
                        try await Task.sleep(nanoseconds: 50_000_000)
                    }
                }
                overlay.close()
                try await Task.sleep(nanoseconds: 120_000_000)   // let the countdown fade off the screen
                guard let self, case .countdown = phase else { return }
                log = CursorLogBuilder(geometry: prep.geometry, info: prep.info)
                try await recorder.start()
                beginRecording()
            } catch is CancellationError {
            } catch {
                self?.fail(error)
            }
        }
    }

    private func beginRecording() {
        phase = .recording
        let watcher = CursorWatcher { [weak self] point, buttons, shape, overOwn in
            guard let self, let recorder else { return }
            log?.observe(videoTime: recorder.videoTime(atHost: ScreenRecorder.hostNow()), global: point, buttons: buttons,
                         shape: shape, overOwnControls: overOwn)
        }
        watcher.start()
        self.watcher = watcher
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.elapsed = self?.recorder?.clock.elapsed(ScreenRecorder.hostNow()) ?? 0 }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: While recording

    func togglePause() {
        switch phase {
        case .recording: recorder?.pause(); phase = .paused
        case .paused: recorder?.resume(); phase = .recording
        default: break
        }
    }

    /// Cancel during the countdown: nothing is kept.
    func cancel() {
        guard case .countdown = phase else { return }
        countdownTask?.cancel()
        let recorder = self.recorder, camera = self.camera
        Task { await recorder?.discard(); await Self.discard(camera) }
        cleanUp()
    }

    /// Delete (the control's trash button, after its confirm): stops and keeps nothing.
    func deleteRecording() {
        guard phase == .recording || phase == .paused, let recorder else { return }
        // Asks first (Mari, 2026-11-16). The recording carries on behind the question, so Cancel loses nothing.
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Delete this recording?"
        alert.informativeText = "What you've recorded so far will be thrown away. This can't be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard phase == .recording || phase == .paused else { return }   // stopped in the meantime (shortcut)
        watcher?.stop()
        let camera = self.camera
        Task { await recorder.discard(); await Self.discard(camera) }
        cleanUp()
    }

    /// Throws away the camera's file, and the project folder it made if nothing else is in it.
    private static func discard(_ camera: CameraRecorder?) async {
        guard let camera else { return }
        await camera.discard()
        let package = camera.fileURL.deletingLastPathComponent()
        if (try? FileManager.default.contentsOfDirectory(atPath: package.path))?.isEmpty ?? false {
            try? FileManager.default.removeItem(at: package)
        }
    }

    /// Stop: finishes the file, saves a project with the cursor log beside it, and opens it in the editor.
    func stop() {
        guard phase == .recording || phase == .paused, let recorder else { return }
        phase = .finishing
        watcher?.stop()
        NSApp.activate()   // asked now, while the Stop click or shortcut still counts as the user's own action
        bubble?.close(); bubble = nil
        let camera = self.camera
        Task {
            do {
                let duration = try await recorder.stop()
                log?.finish(at: duration)
                let cameraTake = await camera?.finish(duration: duration)
                let package = try await saveProject(video: recorder.fileURL, sound: recorder.soundTracks, camera: cameraTake)
                await EditorModel.shared.openProject(package)
                EditorModel.shared.isFreshRecording = true
                cleanUp()   // after opening, so the window comes forward already showing the recording
            } catch {
                fail(error)
            }
        }
    }

    private func saveProject(video: URL, sound: [AudioTrack.Kind], camera: CameraRecording?) async throws -> URL {
        let info = try await VideoInfo.load(video)
        var project = Project(source: info.sourceVideo)
        project.cursor = log?.track ?? CursorTrack()
        project.camera = camera
        // Name the sound tracks, if the file has the ones asked for (a source that sent nothing leaves no track).
        let inFile = (try? await AVURLAsset(url: video).loadTracks(withMediaType: .audio).count) ?? 0
        if inFile == sound.count { project.timeline.audioTracks = sound.enumerated().map { AudioTrack(index: $0, kind: $1) } }
        let package = video.deletingPathExtension().appendingPathExtension(Settings.projectExtension)
        try ProjectStore.save(project, sourceURL: video, to: package)
        return package
    }

    private func fail(_ error: Error) {
        let recorder = self.recorder, camera = self.camera
        if phase != .finishing { Task { await recorder?.discard(); await Self.discard(camera) } }
        cleanUp()
        EditorModel.shared.errorMessage = "Recording stopped. \(error.localizedDescription)"
    }

    private func cleanUp() {
        watcher?.stop(); watcher = nil
        timer?.invalidate(); timer = nil
        countdown?.close(); countdown = nil
        panel?.close(); panel = nil
        highlight?.close(); highlight = nil
        bubble?.close(); bubble = nil
        camera = nil
        recorder = nil; log = nil; countdownTask = nil
        phase = .idle; elapsed = 0
        bringEditorForward()
    }

    /// Shows the editor window in front of whatever app was being recorded. `orderFrontRegardless`
    /// works even when macOS won't let the app become active from the background.
    private func bringEditorForward() {
        let windows = hiddenWindows.isEmpty
            ? NSApp.windows.filter { !($0 is NSPanel) && !($0 is OverlayWindow) && $0.canBecomeMain }
            : hiddenWindows
        hiddenWindows = []
        NSApp.activate()
        windows.forEach { $0.deminiaturize(nil); $0.orderFrontRegardless(); $0.makeKey() }
    }

    // MARK: Helpers

    /// For the debug snapshot: the floating control as it looks 12 s into a recording (nothing is recorded).
    func debugControlPanelView() -> NSView? {
        phase = .recording; elapsed = 12
        let p = RecordingControlPanel(controller: self)
        p.show(on: NSScreen.main)
        panel = p
        return p.contentView
    }

    /// The editor window(s), not the overlays or the floating control.
    private func visibleMainWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) && !($0 is OverlayWindow) && $0.canBecomeMain }
    }

    /// ~/Movies/Video Editor/Recording 2026-11-13 at 14.05.22.mov
    static func newRecordingURL() throws -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        let folder = movies.appendingPathComponent(Settings.recordingsFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return folder.appendingPathComponent("Recording \(f.string(from: Date())).mov")
    }

    /// "0:07" or "1:02:07".
    static func timerText(_ s: Double) -> String {
        let t = Int(s)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}
