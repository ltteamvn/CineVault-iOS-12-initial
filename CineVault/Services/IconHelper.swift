import UIKit

/// Provides SF Symbols on iOS 13+ and crisp CoreGraphics fallback icons on iOS 12.0.
enum IconHelper {
    static func icon(_ systemName: String, pointSize: CGFloat = 18, color: UIColor = .white) -> UIImage? {
        if #available(iOS 13.0, *) {
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            if let img = UIImage(systemName: systemName, withConfiguration: config) {
                return img.withTintColor(color, renderingMode: .alwaysOriginal)
            }
        }
        return drawFallbackIcon(for: systemName, size: max(pointSize + 4, 20), color: color)
    }

    private static func drawFallbackIcon(for name: String, size: CGFloat, color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(color.cgColor)
            cg.setFillColor(color.cgColor)
            cg.setLineWidth(1.8)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            let rect = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)

            if name.contains("play") || name.contains("film") || name.contains("tv") || name.contains("video") {
                // Play triangle inside rounded frame
                let box = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 2), cornerRadius: 3.5)
                box.stroke()
                let tri = UIBezierPath()
                let cx = rect.midX
                let cy = rect.midY
                let r = size * 0.16
                tri.move(to: CGPoint(x: cx - r * 0.6, y: cy - r))
                tri.addLine(to: CGPoint(x: cx + r, y: cy))
                tri.addLine(to: CGPoint(x: cx - r * 0.6, y: cy + r))
                tri.close()
                tri.fill()
            } else if name.contains("xmark") {
                cg.move(to: CGPoint(x: rect.minX + 3, y: rect.minY + 3))
                cg.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.maxY - 3))
                cg.move(to: CGPoint(x: rect.maxX - 3, y: rect.minY + 3))
                cg.addLine(to: CGPoint(x: rect.minX + 3, y: rect.maxY - 3))
                cg.strokePath()
            } else if name.contains("plus") {
                cg.move(to: CGPoint(x: rect.midX, y: rect.minY + 2))
                cg.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 2))
                cg.move(to: CGPoint(x: rect.minX + 2, y: rect.midY))
                cg.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.midY))
                cg.strokePath()
            } else if name.contains("chevron.left") || name.contains("chevron.backward") {
                cg.move(to: CGPoint(x: rect.midX + 3, y: rect.minY + 3))
                cg.addLine(to: CGPoint(x: rect.midX - 4, y: rect.midY))
                cg.addLine(to: CGPoint(x: rect.midX + 3, y: rect.maxY - 3))
                cg.strokePath()
            } else if name.contains("lock") {
                let body = UIBezierPath(roundedRect: CGRect(x: rect.minX + 2, y: rect.midY - 1, width: rect.width - 4, height: rect.height * 0.48), cornerRadius: 2.5)
                body.fill()
                let shackle = UIBezierPath(arcCenter: CGPoint(x: rect.midX, y: rect.midY - 1), radius: rect.width * 0.24, startAngle: .pi, endAngle: 0, clockwise: true)
                shackle.stroke()
            } else if name.contains("speaker") {
                let cone = UIBezierPath()
                cone.move(to: CGPoint(x: rect.minX + 2, y: rect.midY - 3))
                cone.addLine(to: CGPoint(x: rect.midX - 2, y: rect.midY - 3))
                cone.addLine(to: CGPoint(x: rect.midX + 3, y: rect.minY + 2))
                cone.addLine(to: CGPoint(x: rect.midX + 3, y: rect.maxY - 2))
                cone.addLine(to: CGPoint(x: rect.midX - 2, y: rect.midY + 3))
                cone.addLine(to: CGPoint(x: rect.minX + 2, y: rect.midY + 3))
                cone.close()
                cone.fill()
                if name.contains("slash") {
                    cg.move(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 2))
                    cg.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 2))
                    cg.strokePath()
                } else {
                    let arc = UIBezierPath(arcCenter: CGPoint(x: rect.midX + 3, y: rect.midY), radius: 5, startAngle: -.pi / 3, endAngle: .pi / 3, clockwise: true)
                    arc.stroke()
                }
            } else if name.contains("gear") {
                let circle = UIBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3))
                circle.stroke()
                let inner = UIBezierPath(ovalIn: rect.insetBy(dx: size * 0.3, dy: size * 0.3))
                inner.fill()
            } else if name.contains("shield") {
                let p = UIBezierPath()
                p.move(to: CGPoint(x: rect.midX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 4))
                p.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.midY + 2))
                p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                p.addLine(to: CGPoint(x: rect.minX + 2, y: rect.midY + 2))
                p.addLine(to: CGPoint(x: rect.minX + 1, y: rect.minY + 4))
                p.close()
                p.stroke()
            } else if name.contains("arrow.clockwise") {
                let arc = UIBezierPath(arcCenter: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width * 0.36, startAngle: 0.2, endAngle: .pi * 1.8, clockwise: true)
                arc.stroke()
            } else if name.contains("magnifyingglass") {
                let circleRect = CGRect(x: rect.minX + 1, y: rect.minY + 1, width: rect.width * 0.68, height: rect.height * 0.68)
                UIBezierPath(ovalIn: circleRect).stroke()
                cg.move(to: CGPoint(x: circleRect.maxX - 1, y: circleRect.maxY - 1))
                cg.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY - 1))
                cg.strokePath()
            } else if name.contains("star") {
                let box = UIBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 4)
                box.stroke()
            } else if name.contains("square.on.square") {
                UIBezierPath(roundedRect: CGRect(x: rect.minX + 4, y: rect.minY + 1, width: rect.width - 6, height: rect.height - 6), cornerRadius: 2).stroke()
                UIBezierPath(roundedRect: CGRect(x: rect.minX + 1, y: rect.minY + 4, width: rect.width - 6, height: rect.height - 6), cornerRadius: 2).stroke()
            } else {
                UIBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3)).stroke()
            }
        }
    }
}
