import CoreGraphics
import Foundation

public enum CoordinateMapper {
    public static func cgDisplayRect(fromAppKitFrame frame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let cgY = primaryScreenHeight - (frame.origin.y + frame.height)
        return CGRect(x: frame.origin.x, y: cgY, width: frame.width, height: frame.height)
    }

    public static func normalizedToScreen(
        visionPoint: CGPoint,
        displayRect: CGRect,
        settings: HandNavSettings
    ) -> CGPoint {
        let s = settings.validated()
        // Mirror horizontally so moving hand right moves cursor right, and flip Y from Vision bottom-left to Quartz top-left.
        let mx = 1.0 - visionPoint.x
        let my = 1.0 - visionPoint.y

        let spanX = s.activeMaxX - s.activeMinX
        let spanY = s.activeMaxY - s.activeMinY

        let rawU = (mx - s.activeMinX) / spanX
        let rawV = (my - s.activeMinY) / spanY

        let scaledU = 0.5 + (rawU - 0.5) * s.cursorSpeed
        let scaledV = 0.5 + (rawV - 0.5) * s.cursorSpeed

        let u = min(max(scaledU, 0.0), 1.0)
        let v = min(max(scaledV, 0.0), 1.0)

        return CGPoint(
            x: displayRect.minX + u * displayRect.width,
            y: displayRect.minY + v * displayRect.height
        )
    }
}

public struct CursorSmoother: Sendable {
    public private(set) var currentPoint: CGPoint?

    public init() {}

    public mutating func reset() {
        currentPoint = nil
    }

    public mutating func update(
        target: CGPoint,
        settings: HandNavSettings,
        dampingFactor: Double = 1.0
    ) -> CGPoint? {
        guard let current = currentPoint else {
            currentPoint = target
            return target
        }

        let dx = target.x - current.x
        let dy = target.y - current.y
        let distance = hypot(dx, dy)

        if distance < settings.deadzonePoints {
            return nil
        }

        // Higher `settings.smoothing` means stronger smoothing (smaller alpha).
        // Velocity boost keeps fast arm sweeps responsive while keeping resting hand steady.
        let baseAlpha = 1.0 - settings.smoothing
        let velocityFactor = min(max(distance / 45.0, 0.35), 1.35)
        let alpha = min(max(baseAlpha * velocityFactor * dampingFactor, 0.03), 1.0)

        let next = CGPoint(
            x: current.x + dx * alpha,
            y: current.y + dy * alpha
        )
        currentPoint = next
        return next
    }
}
