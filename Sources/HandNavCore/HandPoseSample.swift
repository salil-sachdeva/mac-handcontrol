import CoreGraphics
import Foundation

public enum HandJoint: String, CaseIterable, Sendable, Hashable {
    case wrist
    case thumbCMC
    case thumbMP
    case thumbIP
    case thumbTip
    case indexMCP
    case indexPIP
    case indexDIP
    case indexTip
    case middleMCP
    case middlePIP
    case middleDIP
    case middleTip
    case ringMCP
    case ringPIP
    case ringDIP
    case ringTip
    case littleMCP
    case littlePIP
    case littleDIP
    case littleTip

    public static let skeletonEdges: [(HandJoint, HandJoint)] = [
        (.wrist, .thumbCMC), (.thumbCMC, .thumbMP), (.thumbMP, .thumbIP), (.thumbIP, .thumbTip),
        (.wrist, .indexMCP), (.indexMCP, .indexPIP), (.indexPIP, .indexDIP), (.indexDIP, .indexTip),
        (.wrist, .middleMCP), (.middleMCP, .middlePIP), (.middlePIP, .middleDIP), (.middleDIP, .middleTip),
        (.wrist, .ringMCP), (.ringMCP, .ringPIP), (.ringPIP, .ringDIP), (.ringDIP, .ringTip),
        (.wrist, .littleMCP), (.littleMCP, .littlePIP), (.littlePIP, .littleDIP), (.littleDIP, .littleTip),
        (.indexMCP, .middleMCP), (.middleMCP, .ringMCP), (.ringMCP, .littleMCP)
    ]
}

public struct JointPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var confidence: Float

    public init(x: Double, y: Double, confidence: Float = 1.0) {
        self.x = x
        self.y = y
        self.confidence = confidence
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }

    public func distance(to other: JointPoint, aspectRatio: Double = 1.0) -> Double {
        hypot((x - other.x) * aspectRatio, y - other.y)
    }
}

public struct HandPoseSample: Sendable, Equatable {
    public var timestamp: TimeInterval
    public var joints: [HandJoint: JointPoint]
    public var minConfidence: Float
    public var aspectRatio: Double

    public init(
        timestamp: TimeInterval,
        joints: [HandJoint: JointPoint],
        minConfidence: Float = 0.3,
        aspectRatio: Double = 4.0 / 3.0
    ) {
        self.timestamp = timestamp
        self.joints = joints
        self.minConfidence = minConfidence
        self.aspectRatio = aspectRatio
    }

    public func point(_ joint: HandJoint, minConfidence override: Float? = nil) -> JointPoint? {
        let threshold = override ?? minConfidence
        guard let pt = joints[joint], pt.confidence >= threshold else {
            return nil
        }
        return pt
    }

    public func handScale() -> Double? {
        guard let wrist = point(.wrist) else { return nil }
        let ref = point(.middleMCP) ?? point(.indexMCP)
        guard let ref else { return nil }
        let scale = wrist.distance(to: ref, aspectRatio: aspectRatio)
        return scale >= 0.03 ? scale : nil
    }

    public func cursorAnchor(mode: TrackingAnchor) -> CGPoint? {
        switch mode {
        case .indexTip:
            return point(.indexTip)?.cgPoint
        case .palm:
            return (point(.middleMCP) ?? point(.wrist))?.cgPoint
        }
    }

    public func palmAnchor() -> CGPoint? {
        let candidates = [point(.wrist), point(.indexMCP), point(.middleMCP), point(.ringMCP)].compactMap { $0 }
        guard !candidates.isEmpty else { return nil }
        let sumX = candidates.reduce(0.0) { $0 + $1.x }
        let sumY = candidates.reduce(0.0) { $0 + $1.y }
        let count = Double(candidates.count)
        return CGPoint(x: sumX / count, y: sumY / count)
    }
}
