import AppKit
import SwiftUI

public final class MenuBarGaugeRenderer {
    /// Half-angle (in degrees) of the top (12 o'clock) and bottom (6 o'clock) notches
    /// separating the left (weekly) and right (hourly) half-ring arcs.
    internal static let notchHalfAngle: CGFloat = 16.0
    
    public static func renderGaugeIcon(
        antigravity: MenuBarQuotaMetrics,
        gemini: MenuBarQuotaMetrics
    ) -> NSImage {
        let width: CGFloat = 46
        let height: CGFloat = 20
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            let gaugeDiameter: CGFloat = 16
            let yOffset: CGFloat = (height - gaugeDiameter) / 2
            let lineWidth: CGFloat = 1.8
            let baseStrokeColor = NSColor.black
            
            // 1. Antigravity Gauge (Left)
            let agyRect = NSRect(x: 2, y: yOffset, width: gaugeDiameter, height: gaugeDiameter)
            drawSplitCircularGauge(
                in: agyRect,
                leftPercent: antigravity.weeklyPercent,
                rightPercent: antigravity.hourlyPercent,
                lineWidth: lineWidth,
                baseColor: baseStrokeColor
            )
            let agyLogoRect = NSRect(x: 5.2, y: yOffset + 3.0, width: 9.6, height: 10.0)
            drawAntigravityEmblem(
                in: agyLogoRect,
                color: baseStrokeColor.withAlphaComponent(antigravity.isAvailable ? 0.95 : 0.45)
            )
            
            // 2. Gemini Gauge (Right)
            let gemRect = NSRect(x: 24, y: yOffset, width: gaugeDiameter, height: gaugeDiameter)
            drawSplitCircularGauge(
                in: gemRect,
                leftPercent: gemini.weeklyPercent,
                rightPercent: gemini.hourlyPercent,
                lineWidth: lineWidth,
                baseColor: baseStrokeColor
            )
            let gemLogoRect = NSRect(x: 26.25, y: yOffset + 2.25, width: 11.5, height: 11.5)
            drawGeminiSparkle(
                in: gemLogoRect,
                color: baseStrokeColor.withAlphaComponent(gemini.isAvailable ? 0.95 : 0.45)
            )
            return true
        }
        
        image.isTemplate = true
        return image
    }
    
    public static func renderGaugeIcon(
        agyPercent: Double?,
        geminiPercent: Double?
    ) -> NSImage {
        renderGaugeIcon(
            antigravity: MenuBarQuotaMetrics(weeklyPercent: nil, hourlyPercent: agyPercent),
            gemini: MenuBarQuotaMetrics(weeklyPercent: nil, hourlyPercent: geminiPercent)
        )
    }
    
    private static func drawSplitCircularGauge(
        in rect: NSRect,
        leftPercent: Double?,
        rightPercent: Double?,
        lineWidth: CGFloat,
        baseColor: NSColor
    ) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = (rect.width - lineWidth) / 2
        let arcSpan = 180.0 - (2.0 * notchHalfAngle)
        
        // Left half (Weekly): sweeps bottom-to-top clockwise from (270 - gap) through 180 to (90 + gap).
        let leftStart: CGFloat = 270.0 - notchHalfAngle
        let leftEnd: CGFloat = 90.0 + notchHalfAngle
        drawHalfArc(
            center: center,
            radius: radius,
            startAngle: leftStart,
            endAngle: leftEnd,
            clockwise: true,
            lineWidth: lineWidth,
            color: baseColor.withAlphaComponent(leftPercent != nil ? 0.25 : 0.14)
        )
        if let leftPercent = leftPercent {
            let fraction = min(max(leftPercent / 100.0, 0.0), 1.0)
            if fraction > 0.01 {
                drawHalfArc(
                    center: center,
                    radius: radius,
                    startAngle: leftStart,
                    endAngle: leftStart - (fraction * arcSpan),
                    clockwise: true,
                    lineWidth: lineWidth,
                    color: baseColor.withAlphaComponent(0.95)
                )
            }
        }
        
        // Right half (5-Hour): sweeps bottom-to-top counter-clockwise from (-90 + gap) through 0 to (90 - gap).
        let rightStart: CGFloat = -90.0 + notchHalfAngle
        let rightEnd: CGFloat = 90.0 - notchHalfAngle
        drawHalfArc(
            center: center,
            radius: radius,
            startAngle: rightStart,
            endAngle: rightEnd,
            clockwise: false,
            lineWidth: lineWidth,
            color: baseColor.withAlphaComponent(rightPercent != nil ? 0.25 : 0.14)
        )
        if let rightPercent = rightPercent {
            let fraction = min(max(rightPercent / 100.0, 0.0), 1.0)
            if fraction > 0.01 {
                drawHalfArc(
                    center: center,
                    radius: radius,
                    startAngle: rightStart,
                    endAngle: rightStart + (fraction * arcSpan),
                    clockwise: false,
                    lineWidth: lineWidth,
                    color: baseColor.withAlphaComponent(0.95)
                )
            }
        }
    }
    
    private static func drawHalfArc(
        center: NSPoint,
        radius: CGFloat,
        startAngle: CGFloat,
        endAngle: CGFloat,
        clockwise: Bool,
        lineWidth: CGFloat,
        color: NSColor
    ) {
        let path = NSBezierPath()
        path.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: clockwise
        )
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    
    private static func drawAntigravityEmblem(in rect: NSRect, color: NSColor) {
        let origMinX: CGFloat = 14.0
        let origMinY: CGFloat = 18.4
        let origWidth: CGFloat = 82.0
        let origHeight: CGFloat = 76.0
        
        let scaleX = rect.width / origWidth
        let scaleY = rect.height / origHeight
        
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(
                x: rect.minX + (x - origMinX) * scaleX,
                y: rect.minY + (origHeight - (y - origMinY)) * scaleY
            )
        }
        
        let path = NSBezierPath()
        path.move(to: pt(89.6992, 93.695))
        path.curve(to: pt(94.9492, 88.445), controlPoint1: pt(94.3659, 97.195), controlPoint2: pt(101.366, 94.8617))
        path.curve(to: pt(55.8659, 18.445), controlPoint1: pt(75.6992, 69.7783), controlPoint2: pt(79.7825, 18.445))
        path.curve(to: pt(16.7825, 88.445), controlPoint1: pt(31.9492, 18.445), controlPoint2: pt(36.0325, 69.7783))
        path.curve(to: pt(22.0325, 93.695), controlPoint1: pt(9.78251, 95.445), controlPoint2: pt(17.3658, 97.195))
        path.curve(to: pt(55.8659, 59.8617), controlPoint1: pt(40.1159, 81.445), controlPoint2: pt(38.9492, 59.8617))
        path.curve(to: pt(89.6992, 93.695), controlPoint1: pt(72.7825, 59.8617), controlPoint2: pt(71.6159, 81.445))
        path.close()
        
        color.setFill()
        path.fill()
    }
    
    private static func drawGeminiSparkle(in rect: NSRect, color: NSColor) {
        let midX = rect.midX
        let midY = rect.midY
        let minX = rect.minX
        let maxX = rect.maxX
        let minY = rect.minY
        let maxY = rect.maxY
        
        let insetX = (maxX - minX) * 0.18
        let insetY = (maxY - minY) * 0.18
        
        let path = NSBezierPath()
        path.move(to: NSPoint(x: midX, y: maxY))
        path.curve(to: NSPoint(x: maxX, y: midY), controlPoint1: NSPoint(x: midX + insetX, y: midY + insetY), controlPoint2: NSPoint(x: midX + insetX, y: midY + insetY))
        path.curve(to: NSPoint(x: midX, y: minY), controlPoint1: NSPoint(x: midX + insetX, y: midY - insetY), controlPoint2: NSPoint(x: midX + insetX, y: midY - insetY))
        path.curve(to: NSPoint(x: minX, y: midY), controlPoint1: NSPoint(x: midX - insetX, y: midY - insetY), controlPoint2: NSPoint(x: midX - insetX, y: midY - insetY))
        path.curve(to: NSPoint(x: midX, y: maxY), controlPoint1: NSPoint(x: midX - insetX, y: midY + insetY), controlPoint2: NSPoint(x: midX - insetX, y: midY + insetY))
        path.close()
        
        color.setFill()
        path.fill()
    }
}
