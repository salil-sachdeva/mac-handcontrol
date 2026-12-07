import CoreGraphics
import Foundation

public enum GestureState: String, Sendable, Equatable {
    case paused
    case idleNoHand
    case cursor
    case pinchClick
    case scroll

    public var displayName: String {
        switch self {
        case .paused: return "Paused"
        case .idleNoHand: return "Idle (No Hand)"
        case .cursor: return "Cursor"
        case .pinchClick: return "Pinch / Click"
        case .scroll: return "Scroll"
        }
    }
}

public enum GestureAction: Sendable, Equatable {
    case moveCursor(CGPoint)
    case mouseDown(CGPoint)
    case mouseDragged(CGPoint)
    case mouseUp(CGPoint)
    case scroll(dx: Double, dy: Double)
}

public struct GestureTelemetry: Sendable, Equatable {
    public var state: GestureState
    public var pinchRatio: Double?
    public var isOpenPalm: Bool
    public var isClosedFist: Bool
    public var cursorPoint: CGPoint?
    public var handDetected: Bool

    public init(
        state: GestureState,
        pinchRatio: Double?,
        isOpenPalm: Bool,
        isClosedFist: Bool,
        cursorPoint: CGPoint?,
        handDetected: Bool
    ) {
        self.state = state
        self.pinchRatio = pinchRatio
        self.isOpenPalm = isOpenPalm
        self.isClosedFist = isClosedFist
        self.cursorPoint = cursorPoint
        self.handDetected = handDetected
    }
}

public struct GestureEngine: Sendable {
    public private(set) var state: GestureState

    private var smoother = CursorSmoother()
    private var isMouseDown = false
    private var pinchAnchorPoint: CGPoint?
    private var lastMousePoint: CGPoint?
    private var pinchStartTime: TimeInterval = 0
    private var isDragging = false

    private var handPresentFrames = 0
    private var handLostFrames = 0
    private var pinchEngageFrames = 0
    private var pinchReleaseFrames = 0
    private var pinchMissingFrames = 0
    private var scrollEnterFrames = 0
    private var scrollExitFrames = 0
    private var fistFrames = 0
    private var fistCooldownFrames = 0

    private var lastPalmVisionPoint: CGPoint?

    public init(startPaused: Bool = true) {
        self.state = startPaused ? .paused : .idleNoHand
    }

    public mutating func setPaused(_ paused: Bool) -> [GestureAction] {
        if paused {
            guard state != .paused else { return [] }
            let actions = releaseMouseIfNeeded()
            state = .paused
            resetTransientCounters()
            return actions
        } else {
            guard state == .paused else { return [] }
            state = .idleNoHand
            resetTransientCounters()
            return []
        }
    }

    public mutating func process(
        sample: HandPoseSample?,
        displayRect: CGRect,
        settings rawSettings: HandNavSettings
    ) -> (actions: [GestureAction], telemetry: GestureTelemetry) {
        let settings = rawSettings.validated()
        var actions: [GestureAction] = []

        if fistCooldownFrames > 0 {
            fistCooldownFrames -= 1
        }

        let pinchRatio = sample.flatMap { GestureClassifier.pinchRatio(for: $0) }
        let openPalm = sample.map { GestureClassifier.isOpenPalm($0, settings: settings) } ?? false
        let closedFist = sample.map { GestureClassifier.isClosedFist($0) } ?? false

        if settings.fistPauseEnabled, fistCooldownFrames == 0 {
            if closedFist, state != .pinchClick {
                fistFrames += 1
                if fistFrames >= settings.fistHoldFrames {
                    fistFrames = 0
                    fistCooldownFrames = 20
                    let shouldPause = (state != .paused)
                    actions.append(contentsOf: setPaused(shouldPause))
                    return (
                        actions,
                        GestureTelemetry(
                            state: state,
                            pinchRatio: pinchRatio,
                            isOpenPalm: openPalm,
                            isClosedFist: closedFist,
                            cursorPoint: smoother.currentPoint,
                            handDetected: sample != nil
                        )
                    )
                }
            } else {
                fistFrames = 0
            }
        } else {
            fistFrames = 0
        }

        if state == .paused {
            return (
                actions,
                GestureTelemetry(
                    state: .paused,
                    pinchRatio: pinchRatio,
                    isOpenPalm: openPalm,
                    isClosedFist: closedFist,
                    cursorPoint: nil,
                    handDetected: sample != nil
                )
            )
        }

        guard let sample else {
            handPresentFrames = 0
            handLostFrames += 1
            let lostLimit = isMouseDown ? 3 : 5
            if handLostFrames >= lostLimit {
                actions.append(contentsOf: releaseMouseIfNeeded())
                state = .idleNoHand
                smoother.reset()
                resetTransientCounters()
            }
            return (
                actions,
                GestureTelemetry(
                    state: state,
                    pinchRatio: nil,
                    isOpenPalm: false,
                    isClosedFist: false,
                    cursorPoint: smoother.currentPoint,
                    handDetected: false
                )
            )
        }

        handLostFrames = 0

        switch state {
        case .paused:
            break

        case .idleNoHand:
            if sample.cursorAnchor(mode: settings.trackingAnchor) != nil {
                handPresentFrames += 1
                if handPresentFrames >= 2 {
                    state = .cursor
                    handPresentFrames = 0
                    if let anchor = sample.cursorAnchor(mode: settings.trackingAnchor) {
                        let mapped = CoordinateMapper.normalizedToScreen(
                            visionPoint: anchor,
                            displayRect: displayRect,
                            settings: settings
                        )
                        if let point = smoother.update(target: mapped, settings: settings) {
                            lastMousePoint = point
                            actions.append(.moveCursor(point))
                        }
                    }
                }
            } else {
                handPresentFrames = 0
            }

        case .cursor:
            if settings.fistPauseEnabled && closedFist {
                pinchEngageFrames = 0
                pinchMissingFrames = 0
                scrollEnterFrames = 0
            } else if let ratio = pinchRatio, ratio < settings.pinchEngageThreshold {
                pinchMissingFrames = 0
                pinchEngageFrames += 1
                scrollEnterFrames = 0
                if pinchEngageFrames >= settings.pinchDebounceFrames {
                    pinchEngageFrames = 0
                    pinchReleaseFrames = 0
                    let anchorPoint = currentAnchorScreenPoint(
                        sample: sample,
                        displayRect: displayRect,
                        settings: settings
                    )
                    pinchAnchorPoint = anchorPoint
                    lastMousePoint = anchorPoint
                    pinchStartTime = sample.timestamp
                    isDragging = false
                    isMouseDown = true
                    state = .pinchClick
                    actions.append(.mouseDown(anchorPoint))
                }
            } else if openPalm {
                pinchEngageFrames = 0
                pinchMissingFrames = 0
                scrollEnterFrames += 1
                if scrollEnterFrames >= settings.scrollEnterFrames {
                    scrollEnterFrames = 0
                    scrollExitFrames = 0
                    lastPalmVisionPoint = sample.palmAnchor()
                    state = .scroll
                }
            } else {
                if pinchRatio == nil {
                    pinchMissingFrames += 1
                    if pinchMissingFrames >= 2 {
                        pinchEngageFrames = 0
                    }
                } else {
                    pinchMissingFrames = 0
                    pinchEngageFrames = 0
                }
                scrollEnterFrames = 0
                if let anchor = sample.cursorAnchor(mode: settings.trackingAnchor) {
                    let target = CoordinateMapper.normalizedToScreen(
                        visionPoint: anchor,
                        displayRect: displayRect,
                        settings: settings
                    )
                    // Heavily dampen cursor motion while approaching pinch threshold to prevent click drift.
                    let approachingPinch = (pinchRatio ?? 1.0) < settings.pinchEngageThreshold * 1.25
                    let damping = approachingPinch ? 0.12 : 1.0
                    if let point = smoother.update(target: target, settings: settings, dampingFactor: damping) {
                        lastMousePoint = point
                        actions.append(.moveCursor(point))
                    }
                }
            }

        case .pinchClick:
            if let ratio = pinchRatio, ratio > settings.pinchReleaseThreshold {
                pinchReleaseFrames += 1
                if pinchReleaseFrames >= settings.pinchDebounceFrames {
                    pinchReleaseFrames = 0
                    let releasePoint = lastMousePoint ?? pinchAnchorPoint ?? CGPoint(x: displayRect.midX, y: displayRect.midY)
                    isMouseDown = false
                    isDragging = false
                    pinchAnchorPoint = nil
                    state = .cursor
                    actions.append(.mouseUp(releasePoint))
                }
            } else {
                pinchReleaseFrames = 0
                if settings.dragEnabled,
                   (sample.timestamp - pinchStartTime) >= settings.dragHoldDuration,
                   let anchor = sample.cursorAnchor(mode: settings.trackingAnchor),
                   let frozenAnchor = pinchAnchorPoint {
                    let target = CoordinateMapper.normalizedToScreen(
                        visionPoint: anchor,
                        displayRect: displayRect,
                        settings: settings
                    )
                    let distFromAnchor = hypot(target.x - frozenAnchor.x, target.y - frozenAnchor.y)
                    if !isDragging, distFromAnchor >= settings.dragBreakoutPoints {
                        isDragging = true
                    }
                    if isDragging, let dragged = smoother.update(target: target, settings: settings) {
                        lastMousePoint = dragged
                        actions.append(.mouseDragged(dragged))
                    }
                }
            }

        case .scroll:
            if let ratio = pinchRatio, ratio < settings.pinchEngageThreshold {
                scrollExitFrames = 0
                lastPalmVisionPoint = nil
                pinchEngageFrames = 1
                state = .cursor
            } else if !openPalm {
                scrollExitFrames += 1
                if scrollExitFrames >= settings.scrollExitFrames {
                    scrollExitFrames = 0
                    lastPalmVisionPoint = nil
                    state = .cursor
                }
            } else {
                scrollExitFrames = 0
                if let currentPalm = sample.palmAnchor() {
                    if let prevPalm = lastPalmVisionPoint {
                        // Mirror X and flip Y to match screen-space motion.
                        let dxNorm = -(currentPalm.x - prevPalm.x)
                        let dyNorm = -(currentPalm.y - prevPalm.y)

                        let rawDx = dxNorm * displayRect.width * 1.6 * settings.scrollSpeed
                        let rawDy = dyNorm * displayRect.height * 1.6 * settings.scrollSpeed

                        let sign = settings.naturalScrolling ? 1.0 : -1.0
                        let scrollX = settings.horizontalScrollEnabled && abs(rawDx) >= 1.5 ? rawDx * sign : 0.0
                        let scrollY = abs(rawDy) >= 1.5 ? rawDy * sign : 0.0

                        if scrollX != 0.0 || scrollY != 0.0 {
                            actions.append(.scroll(dx: scrollX, dy: scrollY))
                        }
                    }
                    lastPalmVisionPoint = currentPalm
                }
            }
        }

        return (
            actions,
            GestureTelemetry(
                state: state,
                pinchRatio: pinchRatio,
                isOpenPalm: openPalm,
                isClosedFist: closedFist,
                cursorPoint: smoother.currentPoint ?? lastMousePoint,
                handDetected: true
            )
        )
    }

    private func currentAnchorScreenPoint(
        sample: HandPoseSample,
        displayRect: CGRect,
        settings: HandNavSettings
    ) -> CGPoint {
        if let current = smoother.currentPoint ?? lastMousePoint {
            return current
        }
        if let anchor = sample.cursorAnchor(mode: settings.trackingAnchor) {
            return CoordinateMapper.normalizedToScreen(
                visionPoint: anchor,
                displayRect: displayRect,
                settings: settings
            )
        }
        return CGPoint(x: displayRect.midX, y: displayRect.midY)
    }

    private mutating func releaseMouseIfNeeded() -> [GestureAction] {
        guard isMouseDown else { return [] }
        isMouseDown = false
        isDragging = false
        let pt = lastMousePoint ?? pinchAnchorPoint ?? .zero
        pinchAnchorPoint = nil
        return [.mouseUp(pt)]
    }

    private mutating func resetTransientCounters() {
        handPresentFrames = 0
        handLostFrames = 0
        pinchEngageFrames = 0
        pinchReleaseFrames = 0
        pinchMissingFrames = 0
        scrollEnterFrames = 0
        scrollExitFrames = 0
        fistFrames = 0
        lastPalmVisionPoint = nil
    }
}
