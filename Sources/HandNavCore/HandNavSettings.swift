import Foundation

public enum TrackingAnchor: String, Codable, CaseIterable, Sendable {
    case indexTip
    case palm

    public var displayName: String {
        switch self {
        case .indexTip: return "Index Tip"
        case .palm: return "Palm"
        }
    }
}

public struct HandNavSettings: Codable, Equatable, Sendable {
    public var activeMinX: Double = 0.25
    public var activeMaxX: Double = 0.75
    public var activeMinY: Double = 0.25
    public var activeMaxY: Double = 0.75

    public var trackingAnchor: TrackingAnchor = .indexTip
    public var smoothing: Double = 0.35
    public var deadzonePoints: Double = 2.5
    public var cursorSpeed: Double = 1.0

    public var pinchEngageThreshold: Double = 0.38
    public var pinchReleaseThreshold: Double = 0.52
    public var pinchDebounceFrames: Int = 2
    public var dragEnabled: Bool = true
    public var dragHoldDuration: TimeInterval = 0.18
    public var dragBreakoutPoints: Double = 18.0

    public var scrollSpeed: Double = 1.0
    public var naturalScrolling: Bool = true
    public var horizontalScrollEnabled: Bool = true
    public var scrollEnterFrames: Int = 4
    public var scrollExitFrames: Int = 3

    public var fistPauseEnabled: Bool = true
    public var fistHoldFrames: Int = 15

    public var selectedCameraID: String? = nil
    public var selectedDisplayID: UInt32? = nil

    public init() {}

    public func validated() -> HandNavSettings {
        var copy = self
        copy.activeMinX = clamp(copy.activeMinX, min: 0.0, max: 0.85)
        copy.activeMaxX = clamp(copy.activeMaxX, min: copy.activeMinX + 0.10, max: 1.0)
        copy.activeMinY = clamp(copy.activeMinY, min: 0.0, max: 0.85)
        copy.activeMaxY = clamp(copy.activeMaxY, min: copy.activeMinY + 0.10, max: 1.0)

        copy.smoothing = clamp(copy.smoothing, min: 0.05, max: 0.95)
        copy.deadzonePoints = clamp(copy.deadzonePoints, min: 0.0, max: 20.0)
        copy.cursorSpeed = clamp(copy.cursorSpeed, min: 0.5, max: 2.0)

        copy.pinchEngageThreshold = clamp(copy.pinchEngageThreshold, min: 0.10, max: 0.80)
        copy.pinchReleaseThreshold = clamp(copy.pinchReleaseThreshold, min: copy.pinchEngageThreshold + 0.05, max: 1.00)
        copy.pinchDebounceFrames = max(1, min(copy.pinchDebounceFrames, 10))
        copy.dragHoldDuration = clamp(copy.dragHoldDuration, min: 0.05, max: 1.0)
        copy.dragBreakoutPoints = clamp(copy.dragBreakoutPoints, min: 4.0, max: 60.0)

        copy.scrollSpeed = clamp(copy.scrollSpeed, min: 0.2, max: 3.0)
        copy.scrollEnterFrames = max(1, min(copy.scrollEnterFrames, 15))
        copy.scrollExitFrames = max(1, min(copy.scrollExitFrames, 15))
        copy.fistHoldFrames = max(5, min(copy.fistHoldFrames, 45))
        return copy
    }

    private func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(Swift.max(value, lower), upper)
    }
}
