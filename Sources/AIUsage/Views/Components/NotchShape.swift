import SwiftUI

/// Edge-docked notch pill shape with concave outer fillets blending into the screen edge
/// and smooth convex corners on the inner side (just like the MacBook notch in Screenshots 2 & 5).
struct NotchPillShape: Shape {
    var edge: ScreenEdge
    var earRadius: CGFloat = 10
    var cornerRadius: CGFloat = 13

    func path(in rect: CGRect) -> Path {
        switch edge {
        case .top:
            return topNotchPath(in: rect)
        case .bottom:
            return bottomNotchPath(in: rect)
        case .left:
            return leftNotchPath(in: rect)
        case .right:
            return rightNotchPath(in: rect)
        }
    }

    private func topNotchPath(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.height * 0.45, rect.width * 0.12)
        let r = min(cornerRadius, rect.height * 0.5, (rect.width - ear * 2) * 0.45)
        var p = Path()

        // Start at top-left outer ear tip
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Concave top-left shoulder curving downward into left wall
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + ear, y: rect.minY + ear),
            control: CGPoint(x: rect.minX + ear, y: rect.minY)
        )
        // Left vertical edge down to bottom-left corner
        p.addLine(to: CGPoint(x: rect.minX + ear, y: rect.maxY - r))
        // Bottom-left rounded corner
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + ear + r, y: rect.maxY),
            control: CGPoint(x: rect.minX + ear, y: rect.maxY)
        )
        // Bottom horizontal edge
        p.addLine(to: CGPoint(x: rect.maxX - ear - r, y: rect.maxY))
        // Bottom-right rounded corner
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.maxY - r),
            control: CGPoint(x: rect.maxX - ear, y: rect.maxY)
        )
        // Right vertical edge up to concave shoulder
        p.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear))
        // Concave top-right shoulder flaring out to top edge
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - ear, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }

    private func bottomNotchPath(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.height * 0.45, rect.width * 0.12)
        let r = min(cornerRadius, rect.height * 0.5, (rect.width - ear * 2) * 0.45)
        var p = Path()

        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + ear, y: rect.maxY - ear),
            control: CGPoint(x: rect.minX + ear, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + ear, y: rect.minY + r))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + ear + r, y: rect.minY),
            control: CGPoint(x: rect.minX + ear, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - ear - r, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.minY + r),
            control: CGPoint(x: rect.maxX - ear, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.maxY - ear))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.maxX - ear, y: rect.maxY)
        )
        p.closeSubpath()
        return p
    }

    private func leftNotchPath(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.width * 0.45, rect.height * 0.12)
        let r = min(cornerRadius, rect.width * 0.5, (rect.height - ear * 2) * 0.45)
        var p = Path()

        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + ear, y: rect.minY + ear),
            control: CGPoint(x: rect.minX, y: rect.minY + ear)
        )
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY + ear))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + ear + r),
            control: CGPoint(x: rect.maxX, y: rect.minY + ear)
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - ear - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.maxY - ear),
            control: CGPoint(x: rect.maxX, y: rect.maxY - ear)
        )
        p.addLine(to: CGPoint(x: rect.minX + ear, y: rect.maxY - ear))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY),
            control: CGPoint(x: rect.minX, y: rect.maxY - ear)
        )
        p.closeSubpath()
        return p
    }

    private func rightNotchPath(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.width * 0.45, rect.height * 0.12)
        let r = min(cornerRadius, rect.width * 0.5, (rect.height - ear * 2) * 0.45)
        var p = Path()

        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear),
            control: CGPoint(x: rect.maxX, y: rect.minY + ear)
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY + ear))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY + ear + r),
            control: CGPoint(x: rect.minX, y: rect.minY + ear)
        )
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - ear - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: rect.maxY - ear),
            control: CGPoint(x: rect.minX, y: rect.maxY - ear)
        )
        p.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.maxY - ear))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY - ear)
        )
        p.closeSubpath()
        return p
    }
}
