import Foundation

public struct WindowLayout: Sendable {
    public let scale: Double
    public let canvasWidth: Double
    public let canvasHeight: Double
    public init(width: Double, height: Double) {
        scale = max(0.1, min(width / 1600, height / 1080, 1.25))
        canvasWidth = width / scale; canvasHeight = height / scale
    }
    public func columns(cardWidth: Double, gap: Double = 24, inset: Double = 80) -> Int {
        max(1, Int((canvasWidth - inset * 2 + gap) / (cardWidth + gap)))
    }
}
