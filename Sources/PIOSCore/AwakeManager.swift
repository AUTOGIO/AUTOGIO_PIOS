import Foundation
import IOKit.pwr_mgt
import os

/// Abstraction over macOS IOKit power assertions (allows deterministic testing in sandboxed CI).
public protocol PowerAssertionControlling: Sendable {
    func createAssertion(type: String, reason: String) -> IOPMAssertionID?
    func releaseAssertion(_ id: IOPMAssertionID)
}

public struct LivePowerAssertionController: PowerAssertionControlling {
    public init() {}

    public func createAssertion(type: String, reason: String) -> IOPMAssertionID? {
        var assertionID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &assertionID
        )
        return status == kIOReturnSuccess ? assertionID : nil
    }

    public func releaseAssertion(_ id: IOPMAssertionID) {
        IOPMAssertionRelease(id)
    }
}

/// Native macOS power assertion controller using `IOKit.pwr_mgt` (zero `/usr/bin/caffeinate` subprocess).
public final class AwakeManager: Sendable {
    private struct AssertionState {
        var displayAssertionID: IOPMAssertionID?
        var systemAssertionID: IOPMAssertionID?
    }

    private let controller: any PowerAssertionControlling
    private let state = OSAllocatedUnfairLock(initialState: AssertionState())

    public init(controller: any PowerAssertionControlling = LivePowerAssertionController()) {
        self.controller = controller
    }

    deinit {
        stop()
    }

    public var isAwake: Bool {
        state.withLock { $0.displayAssertionID != nil || $0.systemAssertionID != nil }
    }

    @discardableResult
    public func start(reason: String = "PIOS Awake keeping Mac active") -> Bool {
        state.withLock { current in
            if current.displayAssertionID != nil && current.systemAssertionID != nil {
                return true
            }

            if current.displayAssertionID == nil {
                current.displayAssertionID = controller.createAssertion(
                    type: kIOPMAssertionTypePreventUserIdleDisplaySleep,
                    reason: reason
                )
            }
            if current.systemAssertionID == nil {
                current.systemAssertionID = controller.createAssertion(
                    type: kIOPMAssertionTypePreventUserIdleSystemSleep,
                    reason: reason
                )
            }
            return current.displayAssertionID != nil || current.systemAssertionID != nil
        }
    }

    public func stop() {
        state.withLock { current in
            if let dID = current.displayAssertionID {
                controller.releaseAssertion(dID)
                current.displayAssertionID = nil
            }
            if let sID = current.systemAssertionID {
                controller.releaseAssertion(sID)
                current.systemAssertionID = nil
            }
        }
    }

    @discardableResult
    public func toggle(reason: String = "PIOS Awake keeping Mac active") -> Bool {
        if isAwake {
            stop()
            return false
        } else {
            return start(reason: reason)
        }
    }
}
