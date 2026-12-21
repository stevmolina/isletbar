// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// While a call is live, no Isletbar window may appear in a screenshot,
/// a recording or a screen share: not the island, not a popover, menu,
/// tooltip or settings window. Every window of the app is set to
/// `sharingType = .none`, and so is any window that appears during the call.
/// When the call ends, only the windows this guard changed go back.
final class CaptureGuard {
    static let shared = CaptureGuard()

    private(set) var live = false
    /// Windows hidden by the guard, with the sharing type they had before.
    private var changed: [ObjectIdentifier: (window: Weak, before: NSWindow.SharingType)] = [:]
    private var observers: [NSObjectProtocol] = []
    /// Windows that set their own sharing (the island and its copies).
    var managesOwnSharing: (NSWindow) -> Bool = { _ in false }

    final class Weak { weak var window: NSWindow?; init(_ w: NSWindow) { window = w } }

    func apply(live: Bool) {
        self.live = live
        if live {
            NSApp.windows.forEach(hide)
            if observers.isEmpty { watch() }
        } else {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            for entry in changed.values {
                // Panels the island manages already took their own sharing back.
                if let window = entry.window.window, window.sharingType == .none,
                   !managesOwnSharing(window) {
                    window.sharingType = entry.before
                }
            }
            changed = [:]
        }
    }

    /// Hides one window, remembering how it was.
    func hide(_ window: NSWindow) {
        guard live, window.sharingType != .none else { return }
        let id = ObjectIdentifier(window)
        if changed[id] == nil { changed[id] = (Weak(window), window.sharingType) }
        window.sharingType = .none
    }

    private func watch() {
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didUpdateNotification,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let window = note.object as? NSWindow else { return }
                CaptureGuard.shared.hide(window)
            })
        }
    }
}
