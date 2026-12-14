import AppKit
import EditorCore
import SwiftUI

// The area card's recording choices (C1 sound, C2 camera), kept together in one file so they're easy to restyle
// when Mari's camera and microphone mockup arrives. Each choice is a full-width row in the card's look:
// 12 pt text, 13 pt icons, dimmed with a slashed icon when off, a small up-down chevron when it opens a menu.

/// The card's choices, one row each with a thin line between: camera, microphone, Mac sound.
struct RecordingChoices: View {
    @ObservedObject var recorder: RecordingController

    var body: some View {
        VStack(spacing: 0) {
            cameraRow
            divider
            microphoneRow
            divider
            row(isOn: recorder.recordSystemSound) {
                recorder.recordSystemSound.toggle()
            } label: {
                ChoiceRowLabel(icon: recorder.recordSystemSound ? "speaker.wave.2.fill" : "speaker.slash", title: "Mac sound",
                               isOn: recorder.recordSystemSound, showsMenu: false)
            }
            .help("Record what the Mac plays (videos, apps), but not this app" + (recorder.recordSystemSound ? " (on)" : " (off)"))
            .accessibilityLabel("Mac sound")
        }
    }

    private var divider: some View { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1) }

    /// A menu with "No camera" and every connected camera. Remembered between takes.
    private var cameraRow: some View {
        let cam = recorder.chosenCamera
        return row(isOn: cam != nil) {
            PopUpMenu.show([PopUpMenu.Item(title: "No camera", checked: cam == nil) { recorder.chooseCamera(nil) }]
                + (recorder.cameras.isEmpty ? [PopUpMenu.Item(title: "No camera connected", checked: false, enabled: false) {}] : [])
                + recorder.cameras.map { c in PopUpMenu.Item(title: c.name, checked: c.id == cam?.id) { recorder.chooseCamera(c.id) } },
                separatorAfterFirst: true)
        } label: {
            ChoiceRowLabel(icon: cam == nil ? "video.slash" : "video.fill", title: cam?.name ?? "No camera", isOn: cam != nil, showsMenu: true)
        }
        .help(cam == nil ? "Record your camera too: pick one" : "Recording \(cam!.name). Click to change or switch off.")
        .accessibilityLabel("Camera")
    }

    /// With one microphone: a switch, as in C1. With more: a menu ("No microphone", then each one) showing its name.
    @ViewBuilder private var microphoneRow: some View {
        let on = recorder.recordMicrophone
        if recorder.microphones.count > 1 {
            let chosen = recorder.chosenMicrophone
            row(isOn: on) {
                PopUpMenu.show([PopUpMenu.Item(title: "No microphone", checked: !on) { recorder.chooseMicrophone(nil) }]
                    + recorder.microphones.map { m in PopUpMenu.Item(title: m.name, checked: on && m.id == chosen?.id) { recorder.chooseMicrophone(m.id) } },
                    separatorAfterFirst: true)
            } label: {
                ChoiceRowLabel(icon: on ? "mic.fill" : "mic.slash", title: on ? (chosen?.name ?? "Microphone") : "No microphone", isOn: on, showsMenu: true)
            }
            .help(on ? "Recording your voice from \(chosen?.name ?? "the microphone"). Click to change or switch off." : "Microphone off. Click to pick one.")
            .accessibilityLabel("Microphone")
        } else {
            row(isOn: on) { recorder.recordMicrophone.toggle() } label: {
                ChoiceRowLabel(icon: on ? "mic.fill" : "mic.slash", title: "Microphone", isOn: on, showsMenu: false)
            }
            .help("Record your voice from the Mac's microphone" + (on ? " (on)" : " (off)"))
            .accessibilityLabel("Microphone")
        }
    }

    private func row<L: View>(isOn: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) { label().padding(.horizontal, Theme.s4) }
            .buttonStyle(.plain)
            .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// One choice's look: icon, name, and a small up-down chevron when it opens a menu.
private struct ChoiceRowLabel: View {
    let icon: String
    let title: String
    let isOn: Bool
    let showsMenu: Bool

    var body: some View {
        HStack(spacing: Theme.s2) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 18)
            Text(title).font(Theme.fontCallout).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Theme.s2)
            if showsMenu { Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .light)).opacity(0.7) }
        }
        .opacity(isOn ? 1 : 0.45)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.s3)
        .contentShape(Rectangle())
    }
}

/// A plain macOS menu at the pointer, opened from a SwiftUI button (SwiftUI's own Menu can't take a custom row).
/// The chosen item sits under the pointer, like a pop-up button.
@MainActor
enum PopUpMenu {
    struct Item {
        let title: String
        let checked: Bool
        var enabled = true
        let action: () -> Void
    }

    static func show(_ items: [Item], separatorAfterFirst: Bool = false) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var checkedItem: NSMenuItem?
        for (i, item) in items.enumerated() {
            let m = ClosureMenuItem(title: item.title, action: item.action)
            m.state = item.checked ? .on : .off
            m.isEnabled = item.enabled
            menu.addItem(m)
            if item.checked { checkedItem = m }
            if separatorAfterFirst && i == 0 && items.count > 1 { menu.addItem(.separator()) }
        }
        menu.popUp(positioning: checkedItem, at: NSEvent.mouseLocation, in: nil)
    }

    private final class ClosureMenuItem: NSMenuItem {
        private let handler: () -> Void
        init(title: String, action: @escaping () -> Void) {
            handler = action
            super.init(title: title, action: #selector(run), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError() }
        @objc private func run() { handler() }
    }
}
