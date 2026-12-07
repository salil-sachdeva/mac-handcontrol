import ApplicationServices
import CoreGraphics
import Foundation
import HandNavCore
import os

private struct ClickTrackerState: Sendable {
    var lastClickTime: CFAbsoluteTime = 0
    var lastClickPoint: CGPoint = .zero
    var clickState: Int64 = 1
}

final class SystemInputInjector: Sendable {
    private let clickLock = OSAllocatedUnfairLock(initialState: ClickTrackerState())

    func perform(_ actions: [GestureAction]) {
        guard !actions.isEmpty, AXIsProcessTrusted() else { return }

        let source = CGEventSource(stateID: .hidSystemState)

        for action in actions {
            switch action {
            case .moveCursor(let point):
                CGEvent(
                    mouseEventSource: source,
                    mouseType: .mouseMoved,
                    mouseCursorPosition: point,
                    mouseButton: .left
                )?.post(tap: .cghidEventTap)

            case .mouseDown(let point):
                let now = CFAbsoluteTimeGetCurrent()
                let clickState: Int64 = clickLock.withLock { state in
                    let dt = now - state.lastClickTime
                    let dist = hypot(point.x - state.lastClickPoint.x, point.y - state.lastClickPoint.y)
                    if dt <= 0.45, dist <= 25.0 {
                        state.clickState += 1
                    } else {
                        state.clickState = 1
                    }
                    state.lastClickTime = now
                    state.lastClickPoint = point
                    return state.clickState
                }

                if let move = CGEvent(
                    mouseEventSource: source,
                    mouseType: .mouseMoved,
                    mouseCursorPosition: point,
                    mouseButton: .left
                ) {
                    move.post(tap: .cghidEventTap)
                }

                if let down = CGEvent(
                    mouseEventSource: source,
                    mouseType: .leftMouseDown,
                    mouseCursorPosition: point,
                    mouseButton: .left
                ) {
                    down.setIntegerValueField(.mouseEventClickState, value: clickState)
                    down.post(tap: .cghidEventTap)
                }

            case .mouseDragged(let point):
                let clickState = clickLock.withLock { $0.clickState }
                if let drag = CGEvent(
                    mouseEventSource: source,
                    mouseType: .leftMouseDragged,
                    mouseCursorPosition: point,
                    mouseButton: .left
                ) {
                    drag.setIntegerValueField(.mouseEventClickState, value: clickState)
                    drag.post(tap: .cghidEventTap)
                }

            case .mouseUp(let point):
                let clickState = clickLock.withLock { $0.clickState }
                if let up = CGEvent(
                    mouseEventSource: source,
                    mouseType: .leftMouseUp,
                    mouseCursorPosition: point,
                    mouseButton: .left
                ) {
                    up.setIntegerValueField(.mouseEventClickState, value: clickState)
                    up.post(tap: .cghidEventTap)
                }

            case .scroll(let dx, let dy):
                let wheelY = Int32(dy.rounded())
                let wheelX = Int32(dx.rounded())
                guard wheelX != 0 || wheelY != 0 else { continue }
                CGEvent(
                    scrollWheelEvent2Source: source,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: wheelY,
                    wheel2: wheelX,
                    wheel3: 0
                )?.post(tap: .cghidEventTap)
            }
        }
    }
}
