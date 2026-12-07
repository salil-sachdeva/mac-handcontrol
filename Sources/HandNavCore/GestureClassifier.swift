import Foundation

public enum GestureClassifier {
    public static func pinchRatio(for sample: HandPoseSample) -> Double? {
        // Lower confidence floor (0.15) on fingertips survives brief self-occlusion when thumb & index touch.
        guard
            let thumb = sample.point(.thumbTip, minConfidence: 0.15),
            let index = sample.point(.indexTip, minConfidence: 0.15),
            let scale = sample.handScale()
        else {
            return nil
        }
        return thumb.distance(to: index, aspectRatio: sample.aspectRatio) / scale
    }

    public static func isFingerExtended(
        _ sample: HandPoseSample,
        tip: HandJoint,
        pip: HandJoint,
        mcp: HandJoint
    ) -> Bool {
        guard
            let wrist = sample.point(.wrist),
            let tipPt = sample.point(tip),
            let pipPt = sample.point(pip),
            let mcpPt = sample.point(mcp)
        else {
            return false
        }

        let ar = sample.aspectRatio
        let dTip = wrist.distance(to: tipPt, aspectRatio: ar)
        let dPip = wrist.distance(to: pipPt, aspectRatio: ar)
        let dMcp = wrist.distance(to: mcpPt, aspectRatio: ar)
        return dTip > dPip * 1.12 && dTip > dMcp * 1.30
    }

    public static func isFingerCurled(
        _ sample: HandPoseSample,
        tip: HandJoint,
        pip: HandJoint,
        mcp: HandJoint
    ) -> Bool {
        guard
            let wrist = sample.point(.wrist),
            let tipPt = sample.point(tip),
            let pipPt = sample.point(pip),
            let mcpPt = sample.point(mcp)
        else {
            return false
        }

        let ar = sample.aspectRatio
        let dTip = wrist.distance(to: tipPt, aspectRatio: ar)
        let dPip = wrist.distance(to: pipPt, aspectRatio: ar)
        let dMcp = wrist.distance(to: mcpPt, aspectRatio: ar)
        return dTip < dPip * 0.96 || dTip < dMcp * 1.12
    }

    public static func isOpenPalm(_ sample: HandPoseSample, settings: HandNavSettings) -> Bool {
        let fingersExtended =
            isFingerExtended(sample, tip: .indexTip, pip: .indexPIP, mcp: .indexMCP) &&
            isFingerExtended(sample, tip: .middleTip, pip: .middlePIP, mcp: .middleMCP) &&
            isFingerExtended(sample, tip: .ringTip, pip: .ringPIP, mcp: .ringMCP) &&
            isFingerExtended(sample, tip: .littleTip, pip: .littlePIP, mcp: .littleMCP)

        guard fingersExtended else { return false }
        let ratio = pinchRatio(for: sample) ?? 1.0
        return ratio > settings.pinchReleaseThreshold + 0.08
    }

    public static func isClosedFist(_ sample: HandPoseSample) -> Bool {
        let fingersCurled =
            isFingerCurled(sample, tip: .indexTip, pip: .indexPIP, mcp: .indexMCP) &&
            isFingerCurled(sample, tip: .middleTip, pip: .middlePIP, mcp: .middleMCP) &&
            isFingerCurled(sample, tip: .ringTip, pip: .ringPIP, mcp: .ringMCP) &&
            isFingerCurled(sample, tip: .littleTip, pip: .littlePIP, mcp: .littleMCP)

        guard fingersCurled else { return false }

        // Ensure index tip is tucked near indexMCP so pinching never triggers closed-fist pause.
        if let indexTip = sample.point(.indexTip, minConfidence: 0.15),
           let indexMcp = sample.point(.indexMCP),
           let scale = sample.handScale() {
            if indexTip.distance(to: indexMcp, aspectRatio: sample.aspectRatio) >= scale * 0.65 {
                return false
            }
        }

        if let thumb = sample.point(.thumbTip, minConfidence: 0.15),
           let middleMcp = sample.point(.middleMCP),
           let scale = sample.handScale() {
            return thumb.distance(to: middleMcp, aspectRatio: sample.aspectRatio) < scale * 0.95
        }
        return true
    }
}
