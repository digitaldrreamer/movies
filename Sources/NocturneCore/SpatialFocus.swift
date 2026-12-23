import Foundation
import CoreGraphics

public struct FocusTarget: Sendable {
    public var id: String
    public var frame: CGRect
    public init(id: String, frame: CGRect) { self.id = id; self.frame = frame }
}
public enum SpatialFocus {
    public static func next(from origin: FocusTarget, targets: [FocusTarget], x: CGFloat, y: CGFloat) -> String? {
        var best: (id: String, cost: CGFloat)?
        for candidate in targets where candidate.id != origin.id {
            let dx = candidate.frame.midX - origin.frame.midX, dy = candidate.frame.midY - origin.frame.midY
            let forward = dx * x + dy * y
            guard forward > 8 else { continue }
            let side = abs(dx * y - dy * x)
            let cost = forward + side * 3 + side * side / max(40, forward)
            if best == nil || cost < best!.cost { best = (candidate.id, cost) }
        }
        return best?.id
    }
}
