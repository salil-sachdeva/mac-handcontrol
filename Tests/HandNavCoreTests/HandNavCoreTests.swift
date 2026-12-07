import CoreGraphics
import Foundation
import Testing
@testable import HandNavCore

@Suite("HandNavCore Tests")
struct HandNavCoreTests {
    private let display = CGRect(x: 0, y: 0, width: 1000, height: 800)

    // MARK: - Helpers

    private func makeHandSample(
        timestamp: TimeInterval = 0,
        indexTip: CGPoint = CGPoint(x: 0.5, y: 0.5),
        pinchDistance: Double = 0.12,
        scale: Double = 0.20,
        openPalm: Bool = false,
        closedFist: Bool = false
    ) -> HandPoseSample {
        let extPipFactor = 1.35
        let extTipFactor = 1.85
        let curlPipFactor = 1.15
        let curlTipFactor = 0.90

        let pipFactor = closedFist ? curlPipFactor : extPipFactor
        let tipFactor = closedFist ? curlTipFactor : (openPalm ? extTipFactor : 1.50)
        let wrist = CGPoint(x: indexTip.x, y: indexTip.y - scale * (closedFist ? 1.4 : tipFactor))
        let middleMCP = CGPoint(x: wrist.x, y: wrist.y + scale)
        let indexMCP = CGPoint(x: wrist.x - scale * 0.2, y: wrist.y + scale)
        let ringMCP = CGPoint(x: wrist.x + scale * 0.2, y: wrist.y + scale)
        let littleMCP = CGPoint(x: wrist.x + scale * 0.4, y: wrist.y + scale * 0.9)

        var joints: [HandJoint: JointPoint] = [
            .wrist: JointPoint(x: wrist.x, y: wrist.y),
            .indexMCP: JointPoint(x: indexMCP.x, y: indexMCP.y),
            .middleMCP: JointPoint(x: middleMCP.x, y: middleMCP.y),
            .ringMCP: JointPoint(x: ringMCP.x, y: ringMCP.y),
            .littleMCP: JointPoint(x: littleMCP.x, y: littleMCP.y),

            .indexPIP: JointPoint(x: indexMCP.x, y: wrist.y + scale * pipFactor),
            .indexDIP: JointPoint(x: indexMCP.x, y: wrist.y + scale * ((pipFactor + tipFactor) * 0.5)),
            .indexTip: JointPoint(x: indexTip.x, y: closedFist ? wrist.y + scale * tipFactor : indexTip.y),

            .middlePIP: JointPoint(x: middleMCP.x, y: wrist.y + scale * pipFactor),
            .middleDIP: JointPoint(x: middleMCP.x, y: wrist.y + scale * ((pipFactor + tipFactor) * 0.5)),
            .middleTip: JointPoint(x: middleMCP.x, y: wrist.y + scale * tipFactor),

            .ringPIP: JointPoint(x: ringMCP.x, y: wrist.y + scale * pipFactor),
            .ringDIP: JointPoint(x: ringMCP.x, y: wrist.y + scale * ((pipFactor + tipFactor) * 0.5)),
            .ringTip: JointPoint(x: ringMCP.x, y: wrist.y + scale * tipFactor),

            .littlePIP: JointPoint(x: littleMCP.x, y: wrist.y + scale * pipFactor),
            .littleDIP: JointPoint(x: littleMCP.x, y: wrist.y + scale * ((pipFactor + tipFactor) * 0.5)),
            .littleTip: JointPoint(x: littleMCP.x, y: wrist.y + scale * tipFactor),

            .thumbCMC: JointPoint(x: wrist.x - scale * 0.3, y: wrist.y + scale * 0.3),
            .thumbMP: JointPoint(x: wrist.x - scale * 0.4, y: wrist.y + scale * 0.55),
            .thumbIP: JointPoint(x: wrist.x - scale * 0.4, y: wrist.y + scale * 0.75)
        ]

        if closedFist {
            joints[.thumbTip] = JointPoint(x: middleMCP.x, y: middleMCP.y)
        } else {
            let idx = joints[.indexTip]!
            joints[.thumbTip] = JointPoint(x: idx.x - pinchDistance, y: idx.y)
        }

        return HandPoseSample(timestamp: timestamp, joints: joints, aspectRatio: 1.0)
    }

    // MARK: - Coordinate Mapping & Multi-Monitor

    @Test("Coordinate mapping mirrors X, flips Y, and clamps active zone")
    func coordinateMirroringAndClamping() {
        let settings = HandNavSettings() // active 0.25...0.75

        // Vision (0.25, 0.75): mirrored x = 0.75 (right edge), flipped y = 0.25 (top edge)
        let topRight = CoordinateMapper.normalizedToScreen(
            visionPoint: CGPoint(x: 0.25, y: 0.75),
            displayRect: display,
            settings: settings
        )
        #expect(abs(topRight.x - 1000) < 0.01)
        #expect(abs(topRight.y - 0) < 0.01)

        // Vision (0.75, 0.25): mirrored x = 0.25 (left edge), flipped y = 0.75 (bottom edge)
        let bottomLeft = CoordinateMapper.normalizedToScreen(
            visionPoint: CGPoint(x: 0.75, y: 0.25),
            displayRect: display,
            settings: settings
        )
        #expect(abs(bottomLeft.x - 0) < 0.01)
        #expect(abs(bottomLeft.y - 800) < 0.01)

        // Outside active zone clamps cleanly
        let clamped = CoordinateMapper.normalizedToScreen(
            visionPoint: CGPoint(x: 0.05, y: 0.95),
            displayRect: display,
            settings: settings
        )
        #expect(clamped.x == 1000 && clamped.y == 0)
    }

    @Test("Multi-monitor NSScreen to Quartz rect conversion")
    func multiMonitorConversion() {
        let primaryHeight: CGFloat = 1080
        let primary = CoordinateMapper.cgDisplayRect(
            fromAppKitFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            primaryScreenHeight: primaryHeight
        )
        #expect(primary == CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // Secondary display stacked directly above primary in AppKit (y = 1080, height = 900)
        let above = CoordinateMapper.cgDisplayRect(
            fromAppKitFrame: CGRect(x: 0, y: 1080, width: 1440, height: 900),
            primaryScreenHeight: primaryHeight
        )
        #expect(above == CGRect(x: 0, y: -900, width: 1440, height: 900))
    }

    // MARK: - Smoothing & Deadzone

    @Test("Deadzone suppresses micro-jitter and smoothing converges")
    func deadzoneAndSmoothing() {
        var smoother = CursorSmoother()
        let settings = HandNavSettings() // deadzone = 2.5

        let p0 = smoother.update(target: CGPoint(x: 500, y: 400), settings: settings)
        #expect(p0 == CGPoint(x: 500, y: 400))

        // Within deadzone (< 2.5 pt) -> nil
        let jitter = smoother.update(target: CGPoint(x: 501.2, y: 401.0), settings: settings)
        #expect(jitter == nil)

        // Larger move converges toward target without overshooting
        var current = p0!
        let target = CGPoint(x: 700, y: 400)
        for _ in 0..<25 {
            if let next = smoother.update(target: target, settings: settings) {
                #expect(next.x >= current.x && next.x <= target.x)
                current = next
            }
        }
        #expect(abs(current.x - target.x) < 5.0)
    }

    // MARK: - Pinch Scale Invariance, Hysteresis & Drift Freeze

    @Test("Pinch ratio is invariant to hand distance scale")
    func pinchScaleInvariance() {
        let near = makeHandSample(pinchDistance: 0.06, scale: 0.30) // ratio 0.20
        let far = makeHandSample(pinchDistance: 0.02, scale: 0.10)  // ratio 0.20

        let rNear = GestureClassifier.pinchRatio(for: near)!
        let rFar = GestureClassifier.pinchRatio(for: far)!
        #expect(abs(rNear - 0.20) < 1e-6)
        #expect(abs(rFar - 0.20) < 1e-6)
    }

    @Test("Pinch hysteresis, debounce, drift freeze, and drag breakout")
    func pinchHysteresisAndDrag() {
        var engine = GestureEngine(startPaused: false)
        let settings = HandNavSettings() // engage 0.28, release 0.40, debounce 2

        // 2 frames to enter .cursor
        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)

        // 1-frame dip below engage should NOT click
        let oneDip = engine.process(sample: makeHandSample(timestamp: 0.06, pinchDistance: 0.04), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)
        #expect(!oneDip.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))

        // Open hand frame resets pinch debounce counter
        _ = engine.process(sample: makeHandSample(timestamp: 0.075, pinchDistance: 0.12), displayRect: display, settings: settings)

        // 2 consecutive frames below engage -> mouseDown
        _ = engine.process(sample: makeHandSample(timestamp: 0.09, pinchDistance: 0.04), displayRect: display, settings: settings)
        let engage = engine.process(sample: makeHandSample(timestamp: 0.12, pinchDistance: 0.04), displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)
        guard case .mouseDown(let anchor) = engage.actions.first else {
            Issue.record("Expected mouseDown")
            return
        }

        // Stay in hysteresis band (0.45 between 0.38 and 0.52) -> stays pinched, cursor frozen on brief jitter
        let hold = engine.process(
            sample: makeHandSample(timestamp: 0.15, indexTip: CGPoint(x: 0.505, y: 0.505), pinchDistance: 0.090),
            displayRect: display,
            settings: settings
        )
        #expect(engine.state == .pinchClick)
        #expect(hold.actions.isEmpty)

        // Hold past dragHoldDuration (0.18s) and move beyond breakout radius -> mouseDragged
        let drag = engine.process(
            sample: makeHandSample(timestamp: 0.40, indexTip: CGPoint(x: 0.62, y: 0.50), pinchDistance: 0.04),
            displayRect: display,
            settings: settings
        )
        #expect(drag.actions.contains(where: { if case .mouseDragged = $0 { return true }; return false }))

        // 2 frames above release threshold (0.52) -> mouseUp
        _ = engine.process(sample: makeHandSample(timestamp: 0.43, pinchDistance: 0.12), displayRect: display, settings: settings)
        let release = engine.process(sample: makeHandSample(timestamp: 0.46, pinchDistance: 0.12), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)
        #expect(release.actions.contains(where: { if case .mouseUp = $0 { return true }; return false }))
        _ = anchor
    }

    // MARK: - Open-Palm Scroll & Cursor Lockout

    @Test("Open palm scroll emits scroll deltas with strict cursor lockout")
    func openPalmScrollAndLockout() {
        var engine = GestureEngine(startPaused: false)
        var settings = HandNavSettings()

        // Enter .cursor
        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)

        // 4 open-palm frames to enter .scroll
        for i in 0..<4 {
            _ = engine.process(
                sample: makeHandSample(timestamp: 0.06 + Double(i) * 0.03, indexTip: CGPoint(x: 0.5, y: 0.5), pinchDistance: 0.14, openPalm: true),
                displayRect: display,
                settings: settings
            )
        }
        #expect(engine.state == .scroll)

        // Move palm up and right in mirrored space (Vision x decreases, y increases)
        let naturalOut = engine.process(
            sample: makeHandSample(timestamp: 0.20, indexTip: CGPoint(x: 0.46, y: 0.56), pinchDistance: 0.14, openPalm: true),
            displayRect: display,
            settings: settings
        )
        // Strict cursor lockout: zero moveCursor actions
        #expect(!naturalOut.actions.contains(where: { if case .moveCursor = $0 { return true }; return false }))
        guard case .scroll(let dxNat, let dyNat) = naturalOut.actions.first else {
            Issue.record("Expected scroll action")
            return
        }
        #expect(dxNat > 0 && dyNat < 0)

        // Standard scrolling flips signs
        settings.naturalScrolling = false
        let stdOut = engine.process(
            sample: makeHandSample(timestamp: 0.23, indexTip: CGPoint(x: 0.42, y: 0.62), pinchDistance: 0.14, openPalm: true),
            displayRect: display,
            settings: settings
        )
        guard case .scroll(let dxStd, let dyStd) = stdOut.actions.first else {
            Issue.record("Expected scroll action in standard mode")
            return
        }
        #expect(dxStd < 0 && dyStd > 0)
    }

    // MARK: - Safety & Fist Pause Clutch

    @Test("Pause and hand loss release mouse button safely")
    func safetyMouseUpOnPauseAndHandLoss() {
        var engine = GestureEngine(startPaused: false)
        let settings = HandNavSettings()

        // Enter .cursor then .pinchClick
        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.06, pinchDistance: 0.04), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.09, pinchDistance: 0.04), displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)

        // Pausing mid-pinch must emit safety mouseUp
        let pauseActions = engine.setPaused(true)
        #expect(engine.state == .paused)
        #expect(pauseActions.contains(where: { if case .mouseUp = $0 { return true }; return false }))

        // Resume, re-pinch, then lose hand for 3 frames -> safety mouseUp
        _ = engine.setPaused(false)
        _ = engine.process(sample: makeHandSample(timestamp: 0.12, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.15, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.18, pinchDistance: 0.04), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.21, pinchDistance: 0.04), displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)

        _ = engine.process(sample: nil, displayRect: display, settings: settings)
        _ = engine.process(sample: nil, displayRect: display, settings: settings)
        let lostOut = engine.process(sample: nil, displayRect: display, settings: settings)
        #expect(engine.state == .idleNoHand)
        #expect(lostOut.actions.contains(where: { if case .mouseUp = $0 { return true }; return false }))
    }

    @Test("Closed-fist clutch toggles pause only after dwell frames")
    func fistPauseClutch() {
        var engine = GestureEngine(startPaused: false)
        var settings = HandNavSettings()
        settings.fistHoldFrames = 6

        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)

        // 2-frame fist noise is ignored and emits no mouseDown
        let f1 = engine.process(sample: makeHandSample(timestamp: 0.06, closedFist: true), displayRect: display, settings: settings)
        let f2 = engine.process(sample: makeHandSample(timestamp: 0.09, closedFist: true), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)
        #expect(!f1.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))
        #expect(!f2.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))

        // Reset with open hand, then hold fist for 6 frames -> paused with zero mouseDown
        _ = engine.process(sample: makeHandSample(timestamp: 0.12, pinchDistance: 0.12), displayRect: display, settings: settings)
        for i in 0..<6 {
            let out = engine.process(
                sample: makeHandSample(timestamp: 0.15 + Double(i) * 0.03, closedFist: true),
                displayRect: display,
                settings: settings
            )
            #expect(!out.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))
        }
        #expect(engine.state == .paused)
    }

    @Test("Settings validation enforces safe invariants")
    func settingsValidation() {
        var s = HandNavSettings()
        s.activeMinX = 0.80
        s.activeMaxX = 0.20
        s.pinchEngageThreshold = 0.50
        s.pinchReleaseThreshold = 0.30

        let v = s.validated()
        #expect(v.activeMaxX >= v.activeMinX + 0.10)
        #expect(v.pinchReleaseThreshold >= v.pinchEngageThreshold + 0.05)
    }

    @Test("Natural pinch with curled other fingers does not trigger closed fist")
    func naturalPinchWithCurledOtherFingers() {
        var engine = GestureEngine(startPaused: false)
        let settings = HandNavSettings()

        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)

        // Construct a hand with middle/ring/little curled while index & thumb pinch
        var pinchSample = makeHandSample(timestamp: 0.06, pinchDistance: 0.05)
        let wrist = pinchSample.joints[.wrist]!
        let scale = 0.20
        for (tip, pip, mcp) in [
            (HandJoint.middleTip, HandJoint.middlePIP, HandJoint.middleMCP),
            (HandJoint.ringTip, HandJoint.ringPIP, HandJoint.ringMCP),
            (HandJoint.littleTip, HandJoint.littlePIP, HandJoint.littleMCP)
        ] {
            let mcpPt = pinchSample.joints[mcp]!
            pinchSample.joints[pip] = JointPoint(x: mcpPt.x, y: wrist.y + scale * 1.15)
            pinchSample.joints[tip] = JointPoint(x: mcpPt.x, y: wrist.y + scale * 0.90)
        }

        #expect(!GestureClassifier.isClosedFist(pinchSample))

        _ = engine.process(sample: pinchSample, displayRect: display, settings: settings)
        pinchSample.timestamp = 0.09
        let engage = engine.process(sample: pinchSample, displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)
        #expect(engage.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))
    }

    @Test("Low-confidence fingertip occlusion still triggers pinch click")
    func lowConfidenceFingertipPinch() {
        var engine = GestureEngine(startPaused: false)
        let settings = HandNavSettings()

        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)

        var occluded = makeHandSample(timestamp: 0.06, pinchDistance: 0.05)
        if var thumb = occluded.joints[.thumbTip] {
            thumb.confidence = 0.18
            occluded.joints[.thumbTip] = thumb
        }

        _ = engine.process(sample: occluded, displayRect: display, settings: settings)
        occluded.timestamp = 0.09
        let engage = engine.process(sample: occluded, displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)
        #expect(engage.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))
    }

    @Test("Pinching directly from scroll exits scroll and clicks")
    func pinchFromScrollExitsImmediately() {
        var engine = GestureEngine(startPaused: false)
        let settings = HandNavSettings()

        _ = engine.process(sample: makeHandSample(timestamp: 0.00, pinchDistance: 0.12), displayRect: display, settings: settings)
        _ = engine.process(sample: makeHandSample(timestamp: 0.03, pinchDistance: 0.12), displayRect: display, settings: settings)
        for i in 0..<4 {
            _ = engine.process(
                sample: makeHandSample(timestamp: 0.06 + Double(i) * 0.03, pinchDistance: 0.14, openPalm: true),
                displayRect: display,
                settings: settings
            )
        }
        #expect(engine.state == .scroll)

        // Pinch frame 1 exits scroll immediately to .cursor with pinchEngageFrames = 1
        _ = engine.process(sample: makeHandSample(timestamp: 0.21, pinchDistance: 0.05), displayRect: display, settings: settings)
        #expect(engine.state == .cursor)

        // Pinch frame 2 triggers mouseDown immediately
        let clickOut = engine.process(sample: makeHandSample(timestamp: 0.24, pinchDistance: 0.05), displayRect: display, settings: settings)
        #expect(engine.state == .pinchClick)
        #expect(clickOut.actions.contains(where: { if case .mouseDown = $0 { return true }; return false }))
    }
}
