import EditorCore
import Foundation

/// Where recordings are saved and which videos count as "made in the app" (2026-12-18).
enum LocationChecks {
    static func run(tmp: URL) throws {
        print("Recording location")
        let fm = FileManager.default
        let desktop = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").standardizedFileURL.path
        check(RecordingLocation.saveFolder().standardizedFileURL.path == desktop, "new recordings go to ~/Desktop")

        // Names: same second twice must not overwrite (video or project package already there).
        let folder = tmp.appendingPathComponent("desk-\(UUID().uuidString)")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let a = try RecordingLocation.newRecordingURL(in: folder, date: date)
        check(a.lastPathComponent.hasPrefix("Recording 20") && a.pathExtension == "mov", "name is Recording <date> at <time>.mov (\(a.lastPathComponent))")
        try Data("x".utf8).write(to: a)
        let b = try RecordingLocation.newRecordingURL(in: folder, date: date)
        check(b != a && b.lastPathComponent.hasSuffix(" 2.mov"), "a second take in the same second gets \" 2\"")
        try fm.createDirectory(at: b.deletingPathExtension().appendingPathExtension(Settings.projectExtension), withIntermediateDirectories: true)
        let c = try RecordingLocation.newRecordingURL(in: folder, date: date)
        check(c.lastPathComponent.hasSuffix(" 3.mov"), "a leftover project package alone also counts as taken")

        // "Made in the app".
        var recorded = Project(source: SourceVideo(path: a.path, width: 100, height: 100, duration: 1))
        recorded.cursor.capture = CaptureInfo(kind: .area, width: 100, height: 100, scale: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100), name: "Area")
        let imported = Project(source: SourceVideo(path: a.path, width: 100, height: 100, duration: 1))
        let pkg = a.deletingPathExtension().appendingPathExtension(Settings.projectExtension)
        check(RecordingLocation.isMadeInApp(video: a, project: recorded, projectURL: pkg), "a recording on the Desktop (project with a cursor log beside it) counts")
        check(!RecordingLocation.isMadeInApp(video: a, project: imported, projectURL: pkg), "a video dragged in from the Desktop (no cursor log) does not count")
        check(!RecordingLocation.isMadeInApp(video: a, project: recorded, projectURL: tmp.appendingPathComponent("elsewhere/x.\(Settings.projectExtension)")),
              "a project saved somewhere else does not make its video count")
        check(!RecordingLocation.isMadeInApp(video: a, project: nil, projectURL: nil), "no project: does not count")
        let home = fm.homeDirectoryForCurrentUser
        for name in [Settings.recordingsFolderName] + Settings.oldRecordingsFolderNames {
            let old = home.appendingPathComponent("Movies/\(name)/Recording x.mov")
            check(RecordingLocation.isMadeInApp(video: old, project: imported, projectURL: nil), "old folder ~/Movies/\(name) still counts")
        }
        check(!RecordingLocation.isMadeInApp(video: home.appendingPathComponent("Movies/Holiday/clip.mov"), project: imported, projectURL: nil), "another folder in Movies does not count")
        check(!RecordingLocation.isMadeInApp(video: home.appendingPathComponent("Documents/Screen Demo/clip.mov"), project: imported, projectURL: nil), "a folder named Screen Demo outside Movies does not count")
    }
}
