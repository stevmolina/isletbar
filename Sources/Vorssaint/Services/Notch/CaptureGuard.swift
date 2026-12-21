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
    private var watchdog: Timer?
    /// Windows that set their own sharing (the island and its copies).
    var managesOwnSharing: (NSWindow) -> Bool = { _ in false }

    final class Weak { weak var window: NSWindow?; init(_ w: NSWindow) { window = w } }

    func apply(live: Bool) {
        self.live = live
        if live {
            NSApp.windows.forEach(hide)
            if observers.isEmpty { watch() }
            enforce()
            // Windows the island rebuilds just after going live get the same.
            if watchdog == nil {
                let timer = Timer(timeInterval: 1, repeats: true) { _ in CaptureGuard.shared.enforce() }
                RunLoop.main.add(timer, forMode: .common)
                watchdog = timer
            }
        } else {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            watchdog?.invalidate(); watchdog = nil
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
        Self.setServerSharing(window.windowNumber, none: true)
    }

    /// AppKit's setter does not always reach the window server: after a
    /// window has gone back to read-only once, setting `.none` again can
    /// leave it in captures (seen on macOS 27 with the island's panels). So
    /// every window is also set on the window server directly, never through
    /// a read-only step, which a capture could catch.
    func enforce() {
        guard live else { return }
        for window in NSApp.windows where window.windowNumber > 0 {
            if window.sharingType != .none { hide(window) }
            Self.setServerSharing(window.windowNumber, none: true)
        }
    }

    private typealias SetSharing = @convention(c) (Int32, UInt32, Int32) -> Int32
    private typealias MainConnection = @convention(c) () -> Int32
    private static let server: (main: MainConnection, set: SetSharing)? = {
        guard let handle = dlopen(nil, RTLD_NOW),
              let main = dlsym(handle, "CGSMainConnectionID"),
              let set = dlsym(handle, "CGSSetWindowSharingState") else { return nil }
        return (unsafeBitCast(main, to: MainConnection.self), unsafeBitCast(set, to: SetSharing.self))
    }()

    /// Sets the window server's own sharing state for a window, for when
    /// AppKit's setter did not reach it. 0 is none, 1 is read-only.
    static func setServerSharing(_ windowNumber: Int, none: Bool) {
        guard let server, let id = UInt32(exactly: windowNumber) else { return }
        _ = server.set(server.main(), id, none ? 0 : 1)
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

