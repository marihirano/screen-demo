import Foundation

/// Where new recordings are saved, what they're called, and how the app knows a video was made by it.
public enum RecordingLocation {
    /// The Desktop (`~/Desktop`). The app isn't sandboxed, so writing there needs no extra permission.
    public static func saveFolder() -> URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// `<folder>/Recording 2026-11-13 at 14.05.22.mov`. If that video or its project package already exists
    /// (two takes in the same second), " 2", " 3"… is added so nothing is overwritten.
    public static func newRecordingURL(in folder: URL, date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Recording \(f.string(from: date))"
        var n = 1
        while true {
            let name = n == 1 ? base : "\(base) \(n)"
            let video = folder.appendingPathComponent("\(name).mov")
            let package = folder.appendingPathComponent("\(name).\(Settings.projectExtension)")
            let fm = FileManager.default
            if !fm.fileExists(atPath: video.path) && !fm.fileExists(atPath: package.path) { return video }
            n += 1
        }
    }

    /// True for a video in one of the app's older recordings folders (`~/Movies/Screen Demo`, `RecorDemo`, `Video Editor`).
    public static func isInOldRecordingsFolder(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        guard let movies = parts.firstIndex(of: "Movies"), movies + 1 < parts.count - 1 else { return false }
        return ([Settings.recordingsFolderName] + Settings.oldRecordingsFolderNames).contains(parts[movies + 1])
    }

    /// Was this video made by the app's own recorder (so deleting it may move the video to the Trash)?
    /// Yes when it sits in an old recordings folder, or when its project holds a recording's cursor log
    /// (`cursor.capture` is set only by the recorder, never for an imported video) and the project package is
    /// right beside the video. A video dragged in from the Desktop or anywhere else has no such log, so it never counts.
    public static func isMadeInApp(video: URL, project: Project?, projectURL: URL?) -> Bool {
        if isInOldRecordingsFolder(video) { return true }
        guard let project, project.cursor.capture != nil, let projectURL else { return false }
        return video.standardizedFileURL.deletingLastPathComponent().path
            == projectURL.standardizedFileURL.deletingLastPathComponent().path
    }
}
