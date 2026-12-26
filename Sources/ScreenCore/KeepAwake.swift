import Foundation
import IOKit.pwr_mgt

/// Owns one idle-sleep assertion while the lid is open and the screen is unlocked.
public final class KeepAwake {
    private let acquire: () throws -> IOPMAssertionID
    private let release: (IOPMAssertionID) -> Void
    private var assertion: IOPMAssertionID?
    private var running = false
    private var sleeping = false
    private var lidClosed = true
    private var screenLocked = false
    public var isActive: Bool { assertion != nil }
    public var isSleeping: Bool { running && sleeping }

    public init(acquire: @escaping () throws -> IOPMAssertionID = {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn), L10n.text("Wink is keeping the desktop active") as CFString, &id)
        guard result == kIOReturnSuccess else {
            throw ScreenError(L10n.text("Unable to keep this Mac awake. Try reopening Wink."))
        }
        return id
    }, release: @escaping (IOPMAssertionID) -> Void = { IOPMAssertionRelease($0) }) {
        self.acquire = acquire; self.release = release
    }

    public func start(lidClosed: Bool, screenLocked: Bool = false) throws {
        running = true
        self.lidClosed = lidClosed
        self.screenLocked = screenLocked
        try refresh()
    }

    public func lidChanged(closed: Bool) throws {
        lidClosed = closed
        try refresh()
    }

    public func screenLockChanged(locked: Bool) throws {
        screenLocked = locked
        try refresh()
    }

    public func willSleep() {
        sleeping = true
        releaseAssertion()
    }

    public func didWake(lidClosed: Bool, screenLocked: Bool = false) throws {
        sleeping = false
        self.lidClosed = lidClosed
        self.screenLocked = screenLocked
        try refresh()
    }

    public func refresh() throws {
        guard running && !sleeping && !lidClosed && !screenLocked else { releaseAssertion(); return }
        if assertion == nil { assertion = try acquire() }
    }

    public func stop() {
        running = false
        releaseAssertion()
    }

    private func releaseAssertion() {
        if let id = assertion { release(id); assertion = nil }
    }

    deinit { releaseAssertion() }
}
