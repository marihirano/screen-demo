import AppKit
import EditorCore
import SwiftUI

// The area card's recording choices (C1 sound, C2 camera), kept together in one file so they're easy to restyle.

/// The card's choices, one row each (Mari's mockup, 2026-12-17): the name on the left in the secondary colour,
/// a drop-down field on the right showing the current choice (or "Off", dimmed).
struct RecordingChoices: View {
    @ObservedObject var recorder: RecordingController

    var body: some View {
        VStack(spacing: Theme.s4) {
            cameraRow
            microphoneRow
            soundRow
        }
    }

    /// A menu with "No camera" and every connected camera. Remembered between takes.
    private var cameraRow: some View {
        let cam = recorder.chosenCamera
        return CardRow(title: "Camera") {
            DropdownField(text: cam?.name ?? "Off", isOn: cam != nil) {
                PopUpMenu.show([PopUpMenu.Item(title: "No camera", checked: cam == nil) { recorder.chooseCamera(nil) }]
                    + (recorder.cameras.isEmpty ? [PopUpMenu.Item(title: "No camera connected", checked: false, enabled: false) {}] : [])
                    + recorder.cameras.map { c in PopUpMenu.Item(title: c.name, checked: c.id == cam?.id) { recorder.chooseCamera(c.id) } },
                    separatorAfterFirst: true)
            }
        }
        .help(cam == nil ? "Record your camera too: pick one" : "Recording \(cam!.name). Click to change or switch off.")
    }

    /// A menu ("No microphone", then each one) showing the chosen one's name.
    private var microphoneRow: some View {
        let on = recorder.recordMicrophone
        let chosen = recorder.chosenMicrophone
        return CardRow(title: "Microphone") {
            DropdownField(text: on ? (chosen?.name ?? "Default") : "Off", isOn: on) {
                PopUpMenu.show([PopUpMenu.Item(title: "No microphone", checked: !on) { recorder.chooseMicrophone(nil) }]
                    + recorder.microphones.map { m in PopUpMenu.Item(title: m.name, checked: on && m.id == chosen?.id) { recorder.chooseMicrophone(m.id) } },
                    separatorAfterFirst: true)
            }
        }
        .help(on ? "Recording your voice from \(chosen?.name ?? "the microphone"). Click to change or switch off." : "Microphone off. Click to pick one.")
    }

    private var soundRow: some View {
        let on = recorder.recordSystemSound
        return CardRow(title: "System sound") {
            DropdownField(text: on ? "On" : "Off", isOn: on) {
                PopUpMenu.show([PopUpMenu.Item(title: "Off", checked: !on) { recorder.recordSystemSound = false },
                                PopUpMenu.Item(title: "On", checked: on) { recorder.recordSystemSound = true }])
            }
        }
        .help("Record what the Mac plays (videos, apps), but not this app" + (on ? " (on)" : " (off)"))
    }
}

/// A card row: its name on the left in the secondary colour, its control filling the right.
struct CardRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: Theme.s2) {
            Text(title).font(Theme.fontBody).foregroundStyle(Color.white.opacity(0.55))
                .frame(width: 104, alignment: .leading)
            control().frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A drop-down field: the current choice and a down chevron on a slightly lighter fill. Dimmed when it says Off.
private struct DropdownField: View {
    let text: String
    let isOn: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.s2) {
                Text(text).font(Theme.fontBody).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: Theme.s2)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .light)).opacity(0.7)
            }
            .opacity(isOn ? 1 : 0.45)
            .padding(.horizontal, Theme.s3).padding(.vertical, Theme.s2)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.radiusButton).fill(Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
