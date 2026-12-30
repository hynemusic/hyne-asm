import AppKit

/// Tracks whether Ableton Live is the frontmost app.
@MainActor
final class LiveAppMonitor {
    private(set) var isLiveFrontmost = false
    private(set) var livePID: pid_t?
    var onChange: ((Bool) -> Void)?

    nonisolated static func isLive(_ app: NSRunningApplication?) -> Bool {
        app?.bundleIdentifier?.hasPrefix("com.ableton.live") ?? false
    }

    init() {
        update(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.update(app) }
        }
    }

    /// Asks the system instead of trusting the last notification: it can come after the first key press in Live.
    /// `target`: the process a key event is on its way to.
    func refresh(target: pid_t? = nil) {
        #if DEBUG
        if Dev.env("HM_BENCH_WAIT") == "clicks" { isLiveFrontmost = true; return }
        #endif
        let front = NSWorkspace.shared.frontmostApplication
        if !Self.isLive(front), let target, target > 0, let app = NSRunningApplication(processIdentifier: target), Self.isLive(app) {
            update(app)
        } else {
            update(front)
        }
    }

    private func update(_ app: NSRunningApplication?) {
        let live = Self.isLive(app)
        if live { livePID = app?.processIdentifier }
        guard live != isLiveFrontmost else { return }
        isLiveFrontmost = live
        onChange?(live)
    }
}
