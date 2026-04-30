import CoreGraphics
import Foundation

struct PillPositioner {
    static func frame(
        pillSize: CGSize,
        mouseLocation: CGPoint,
        keyWindowFrame: CGRect?,
        screenFrame: CGRect,
        margin: CGFloat = 20
    ) -> CGRect {
        let origin: CGPoint

        if let keyWindowFrame, keyWindowFrame.contains(mouseLocation) {
            origin = CGPoint(
                x: mouseLocation.x + margin,
                y: mouseLocation.y - pillSize.height - margin
            )
        } else if let keyWindowFrame {
            origin = CGPoint(
                x: keyWindowFrame.midX - pillSize.width / 2,
                y: keyWindowFrame.minY + margin
            )
        } else {
            origin = CGPoint(
                x: screenFrame.midX - pillSize.width / 2,
                y: screenFrame.minY + margin
            )
        }

        let clampedX = min(
            max(origin.x, screenFrame.minX + margin),
            screenFrame.maxX - pillSize.width - margin
        )
        let clampedY = min(
            max(origin.y, screenFrame.minY + margin),
            screenFrame.maxY - pillSize.height - margin
        )

        return CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: pillSize)
    }
}
