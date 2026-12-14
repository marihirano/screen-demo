import AppKit
import EditorCore
import SwiftUI

/// Only shown when the Mac hasn't allowed screen recording yet (the choices moved to the area picker, 2026-11-16),
/// or, since C2, when a camera is chosen but macOS refused it.
struct RecordSheet: View {
    @EnvironmentObject private var rec: RecordingController

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            Text("New Recording").font(Theme.fontTitle)
            if rec.showsCameraHelp { CameraPermissionHelp() } else { PermissionHelp() }
        }
        .padding(Theme.s5)
        .frame(width: 420)
        .font(Theme.fontBody)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            rec.refreshPermission()
            if rec.showsCameraHelp {
                if CameraPermission.isGranted { rec.showsCameraHelp = false; rec.setupShown = false; rec.pickArea() }
            } else if rec.hasPermission { rec.setupShown = false; rec.pickArea() }   // allowed: carry on to choosing the area
        }
    }
}

/// Shown when the Mac hasn't allowed screen recording yet.
private struct PermissionHelp: View {
    @EnvironmentObject private var rec: RecordingController

    var body: some View {
        HStack(alignment: .top, spacing: Theme.s3) {
            Image(systemName: "lock.shield").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: Theme.s2) {
                Text("Allow screen recording").font(Theme.fontBody)
                Text("To record your screen, macOS needs your permission. Click Allow, then switch on Video Editor in System Settings › Privacy & Security › Screen & System Audio Recording.")
                    .font(Theme.fontCallout).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
                Text("If macOS asks to quit and reopen Video Editor, do that, then come back here.")
                    .font(Theme.fontCallout).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            Spacer()
            Button("Cancel") { rec.setupShown = false }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
            Button("Allow…") { rec.requestPermission() }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
        }
    }
}

/// Shown when a camera is chosen but macOS hasn't allowed the app to use it (C2). Recording still works without it.
private struct CameraPermissionHelp: View {
    @EnvironmentObject private var rec: RecordingController

    var body: some View {
        HStack(alignment: .top, spacing: Theme.s3) {
            Image(systemName: "video.badge.ellipsis").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: Theme.s2) {
                Text("Allow the camera").font(Theme.fontBody)
                Text("To record your camera, switch on Video Editor in System Settings › Privacy & Security › Camera, then come back here.")
                    .font(Theme.fontCallout).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
                Text("Or record without the camera: your screen and sound are recorded as usual.")
                    .font(Theme.fontCallout).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            Button("Cancel") { rec.showsCameraHelp = false; rec.setupShown = false }
                .buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
            Spacer()
            Button("Record Without Camera") { rec.recordWithoutCamera() }.buttonStyle(QuietButtonStyle())
            Button("Open System Settings") { NSWorkspace.shared.open(CameraPermission.settingsURL) }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
        }
    }
}
