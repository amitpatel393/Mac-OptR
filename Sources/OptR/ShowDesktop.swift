import AppKit

/// Option+D: the Mac version of Win+D. The first press hides every visible
/// app so the desktop shows; the next press brings back exactly those apps
/// and re-activates the one you were using.
///
/// Hiding (rather than minimizing each window) needs no Accessibility
/// permission and restores windows in place, without the Dock animation.
final class ShowDesktop {
    private var hidden: [NSRunningApplication] = []
    private var previousFront: NSRunningApplication?

    func toggle() {
        // Restore if what we hid is still hidden (the user may have
        // reopened some apps by hand in between; those are left alone).
        let stillHidden = hidden.filter { !$0.isTerminated && $0.isHidden }
        if !stillHidden.isEmpty {
            for app in stillHidden { app.unhide() }
            if let front = previousFront, !front.isTerminated {
                front.activate()
            }
            hidden = []
            previousFront = nil
            return
        }

        previousFront = NSWorkspace.shared.frontmostApplication
        let me = NSRunningApplication.current
        hidden = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0 != me
        }
        for app in hidden { app.hide() }
    }
}
