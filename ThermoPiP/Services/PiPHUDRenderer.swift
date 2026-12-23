import UIKit
import CoreVideo
import CoreMedia
import CoreGraphics

/// Renders crisp dark-mode thermal HUD frames into IOSurface-backed CVPixelBuffers
/// suitable for AVSampleBufferDisplayLayer Picture-in-Picture windows.
final class PiPHUDRenderer {
    private var pixelBufferPool: CVPixelBufferPool?
    private var poolSize: CGSize = .zero

    static func targetSize(for theme: PiPTheme) -> CGSize {
        switch theme {
        case .cyber:   return CGSize(width: 840, height: 420)  // 2:1 card
        case .minimal: return CGSize(width: 640, height: 420)  // ~3:2 card
        case .compact: return CGSize(width: 960, height: 220)  // ultra-wide game pill
        }
    }

    func makeSampleBuffer(
        sample: ThermalSample,
        history: [ThermalSample],
        peakC: Double,
        unit: ThermalUnit,
        theme: PiPTheme,
        showHistory: Bool,
        isOverheating: Bool,
        presentationTime: CMTime
    ) -> CMSampleBuffer? {
        let size = Self.targetSize(for: theme)
        guard let pixelBuffer = acquirePixelBuffer(size: size) else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // Flip coordinate system to top-left origin so UIKit/NSString drawing works naturally
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        let rect = CGRect(origin: .zero, size: size)
        switch theme {
        case .cyber:
            drawCyberHUD(in: rect, sample: sample, history: history, peakC: peakC, unit: unit, showHistory: showHistory, isOverheating: isOverheating)
        case .minimal:
            drawMinimalHUD(in: rect, sample: sample, peakC: peakC, unit: unit, isOverheating: isOverheating)
        case .compact:
            drawCompactPill(in: rect, sample: sample, unit: unit, isOverheating: isOverheating)
        }

        return wrapIntoSampleBuffer(pixelBuffer: pixelBuffer, presentationTime: presentationTime)
    }

    // MARK: - Themes

    private func drawCyberHUD(
        in rect: CGRect,
        sample: ThermalSample,
        history: [ThermalSample],
        peakC: Double,
        unit: ThermalUnit,
        showHistory: Bool,
        isOverheating: Bool
    ) {
        let accent = isOverheating
            ? UIColor(red: 1.0, green: 0.25, blue: 0.30, alpha: 1.0)
            : sample.thermalState.uiColor

        // Background gradient
        let bg = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor(red: 0.04, green: 0.06, blue: 0.11, alpha: 1).cgColor,
                UIColor(red: 0.07, green: 0.10, blue: 0.16, alpha: 1).cgColor
            ] as CFArray,
            locations: [0, 1]
        )!
        UIGraphicsGetCurrentContext()?.drawLinearGradient(bg, start: .zero, end: CGPoint(x: rect.width, y: rect.height), options: [])

        // Subtle outer glow border
        let borderRect = rect.insetBy(dx: 8, dy: 8)
        let borderPath = UIBezierPath(roundedRect: borderRect, cornerRadius: 34)
        accent.withAlphaComponent(isOverheating ? 0.85 : 0.42).setStroke()
        borderPath.lineWidth = isOverheating ? 5 : 3
        borderPath.stroke()

        // Header badges
        drawPill(text: "THERMO PIP", origin: CGPoint(x: 34, y: 28), bg: UIColor.white.withAlphaComponent(0.08), fg: UIColor.white.withAlphaComponent(0.72), fontSize: 22)

        let sourceBg = sample.source.isRealHardware
            ? UIColor(red: 0.12, green: 0.78, blue: 0.54, alpha: 0.22)
            : UIColor(red: 0.98, green: 0.75, blue: 0.18, alpha: 0.20)
        let sourceFg = sample.source.isRealHardware
            ? UIColor(red: 0.30, green: 0.95, blue: 0.68, alpha: 1.0)
            : UIColor(red: 1.00, green: 0.84, blue: 0.35, alpha: 1.0)
        drawPill(text: sample.source.badgeText, origin: CGPoint(x: 225, y: 28), bg: sourceBg, fg: sourceFg, fontSize: 22)

        // State pill on right
        let stateText = sample.thermalState.displayNameVi.uppercased()
        let stateFont = UIFont.systemFont(ofSize: 24, weight: .bold)
        let stateSize = (stateText as NSString).size(withAttributes: [.font: stateFont])
        let stateWidth = stateSize.width + 38
        drawPill(
            text: stateText,
            origin: CGPoint(x: rect.width - stateWidth - 34, y: 28),
            bg: accent.withAlphaComponent(0.22),
            fg: accent,
            fontSize: 24
        )

        // Primary temperature readout
        let tempStr = unit.format(sample.primaryTempC, decimals: 1)
        let tempAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 132, weight: .heavy),
            .foregroundColor: UIColor.white
        ]
        (tempStr as NSString).draw(at: CGPoint(x: 34, y: 92), withAttributes: tempAttrs)

        // Peak & battery temp subline
        var subText = "Đỉnh \(unit.format(peakC, decimals: 1))"
        if let batt = sample.batteryTempC {
            subText += "  •  Pin \(unit.format(batt, decimals: 1))"
        } else {
            subText += sample.isCharging ? "  •  Đang sạc" : "  •  Dùng pin"
        }
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
            .foregroundColor: accent.withAlphaComponent(0.95)
        ]
        (subText as NSString).draw(at: CGPoint(x: 40, y: 248), withAttributes: subAttrs)

        // Sparkline chart on right side
        if showHistory {
            let chartRect = CGRect(x: 470, y: 112, width: 332, height: 158)
            drawSparkline(in: chartRect, history: history, accent: accent)
        }

        // Bottom divider
        let divider = UIBezierPath()
        divider.move(to: CGPoint(x: 34, y: 304))
        divider.addLine(to: CGPoint(x: rect.width - 34, y: 304))
        UIColor.white.withAlphaComponent(0.10).setStroke()
        divider.lineWidth = 2
        divider.stroke()

        // Bottom 4 metrics
        let battText = sample.batteryLevel >= 0 ? String(format: "%.0f%%", sample.batteryLevel) : "--"
        let metrics: [(String, String, UIColor)] = [
            ("CPU", String(format: "%.0f%%", sample.cpuPercent), UIColor(red: 0.38, green: 0.78, blue: 1.0, alpha: 1)),
            ("RAM", String(format: "%.0f%%", sample.memoryPercent), UIColor(red: 0.72, green: 0.54, blue: 1.0, alpha: 1)),
            ("PIN", battText, sample.isCharging ? UIColor(red: 0.25, green: 0.92, blue: 0.60, alpha: 1) : .white),
            ("FPS", "\(sample.fps)", UIColor(red: 0.98, green: 0.80, blue: 0.28, alpha: 1))
        ]

        let colWidth = (rect.width - 68) / 4.0
        for (idx, item) in metrics.enumerated() {
            let x = 34 + CGFloat(idx) * colWidth
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.50)
            ]
            let valAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 40, weight: .bold),
                .foregroundColor: item.2
            ]
            (item.0 as NSString).draw(at: CGPoint(x: x + 6, y: 320), withAttributes: labelAttrs)
            (item.1 as NSString).draw(at: CGPoint(x: x + 6, y: 348), withAttributes: valAttrs)
        }
    }

    private func drawMinimalHUD(
        in rect: CGRect,
        sample: ThermalSample,
        peakC: Double,
        unit: ThermalUnit,
        isOverheating: Bool
    ) {
        let accent = isOverheating
            ? UIColor(red: 1.0, green: 0.25, blue: 0.30, alpha: 1.0)
            : sample.thermalState.uiColor

        UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1).setFill()
        UIRectFill(rect)

        let borderPath = UIBezierPath(roundedRect: rect.insetBy(dx: 8, dy: 8), cornerRadius: 36)
        accent.withAlphaComponent(0.5).setStroke()
        borderPath.lineWidth = 4
        borderPath.stroke()

        // Circular gauge ring
        let center = CGPoint(x: 155, y: rect.midY)
        let radius: CGFloat = 104
        let track = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi * 0.75, endAngle: .pi * 0.75, clockwise: true)
        UIColor.white.withAlphaComponent(0.12).setStroke()
        track.lineWidth = 18
        track.lineCapStyle = .round
        track.stroke()

        let normalized = min(1.0, max(0.0, (sample.primaryTempC - 25.0) / 30.0))
        let endAngle = -.pi * 0.75 + (.pi * 1.5 * normalized)
        let progress = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi * 0.75, endAngle: endAngle, clockwise: true)
        accent.setStroke()
        progress.lineWidth = 18
        progress.lineCapStyle = .round
        progress.stroke()

        let iconStr = sample.source.badgeText
        let iconAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: accent
        ]
        let iconSize = (iconStr as NSString).size(withAttributes: iconAttrs)
        (iconStr as NSString).draw(at: CGPoint(x: center.x - iconSize.width / 2, y: center.y - 16), withAttributes: iconAttrs)

        // Large readout
        let tempStr = unit.format(sample.primaryTempC, decimals: 1)
        (tempStr as NSString).draw(at: CGPoint(x: 295, y: 112), withAttributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 108, weight: .heavy),
            .foregroundColor: UIColor.white
        ])

        let detail = "\(sample.thermalState.displayNameVi)  •  Đỉnh \(unit.format(peakC, decimals: 1))"
        (detail as NSString).draw(at: CGPoint(x: 300, y: 248), withAttributes: [
            .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.75)
        ])

        let battStr = sample.batteryLevel >= 0 ? String(format: "Pin %.0f%%", sample.batteryLevel) : "Pin --"
        let sys = String(format: "CPU %.0f%%  •  %@  •  %d FPS", sample.cpuPercent, battStr, sample.fps)
        (sys as NSString).draw(at: CGPoint(x: 300, y: 292), withAttributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium),
            .foregroundColor: accent
        ])
    }

    private func drawCompactPill(
        in rect: CGRect,
        sample: ThermalSample,
        unit: ThermalUnit,
        isOverheating: Bool
    ) {
        let accent = isOverheating
            ? UIColor(red: 1.0, green: 0.25, blue: 0.30, alpha: 1.0)
            : sample.thermalState.uiColor

        UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1).setFill()
        UIRectFill(rect)

        let border = UIBezierPath(roundedRect: rect.insetBy(dx: 8, dy: 8), cornerRadius: 48)
        accent.withAlphaComponent(0.7).setStroke()
        border.lineWidth = 5
        border.stroke()

        // Status dot
        let dotRect = CGRect(x: 42, y: rect.midY - 22, width: 44, height: 44)
        accent.setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        // Temperature
        let tempStr = unit.format(sample.primaryTempC, decimals: 1)
        (tempStr as NSString).draw(at: CGPoint(x: 108, y: 42), withAttributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 106, weight: .heavy),
            .foregroundColor: UIColor.white
        ])

        // Compact metrics right side
        let battStr = sample.batteryLevel >= 0 ? String(format: "%.0f%%", sample.batteryLevel) : "--"
        let info1 = String(format: "CPU %.0f%%   FPS %d", sample.cpuPercent, sample.fps)
        let info2 = "\(sample.thermalState.shortLabel)  •  PIN \(battStr)  •  \(sample.source.badgeText)"
        (info1 as NSString).draw(at: CGPoint(x: 525, y: 50), withAttributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 40, weight: .bold),
            .foregroundColor: accent
        ])
        (info2 as NSString).draw(at: CGPoint(x: 525, y: 112), withAttributes: [
            .font: UIFont.systemFont(ofSize: 30, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.72)
        ])
    }

    private func drawSparkline(in rect: CGRect, history: [ThermalSample], accent: UIColor) {
        let card = UIBezierPath(roundedRect: rect, cornerRadius: 20)
        UIColor.white.withAlphaComponent(0.05).setFill()
        card.fill()
        UIColor.white.withAlphaComponent(0.10).setStroke()
        card.lineWidth = 2
        card.stroke()

        let inner = rect.insetBy(dx: 16, dy: 24)
        let values = history.map(\.primaryTempC)
        guard values.count >= 2 else {
            let waiting = "Đang thu thập..."
            (waiting as NSString).draw(at: CGPoint(x: rect.minX + 64, y: rect.midY - 14), withAttributes: [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.45)
            ])
            return
        }

        let minVal = max(20.0, (values.min() ?? 30.0) - 2.0)
        let maxVal = max(minVal + 5.0, (values.max() ?? 40.0) + 2.0)
        let stepX = inner.width / CGFloat(max(1, values.count - 1))

        let linePath = UIBezierPath()
        let fillPath = UIBezierPath()

        for (i, val) in values.enumerated() {
            let x = inner.minX + CGFloat(i) * stepX
            let norm = (val - minVal) / (maxVal - minVal)
            let y = inner.maxY - CGFloat(norm) * inner.height
            let pt = CGPoint(x: x, y: y)
            if i == 0 {
                linePath.move(to: pt)
                fillPath.move(to: CGPoint(x: x, y: inner.maxY))
                fillPath.addLine(to: pt)
            } else {
                linePath.addLine(to: pt)
                fillPath.addLine(to: pt)
            }
        }
        if let lastX = values.indices.last.map({ inner.minX + CGFloat($0) * stepX }) {
            fillPath.addLine(to: CGPoint(x: lastX, y: inner.maxY))
            fillPath.close()
        }

        accent.withAlphaComponent(0.18).setFill()
        fillPath.fill()

        accent.setStroke()
        linePath.lineWidth = 4.5
        linePath.lineJoinStyle = .round
        linePath.lineCapStyle = .round
        linePath.stroke()
    }

    private func drawPill(text: String, origin: CGPoint, bg: UIColor, fg: UIColor, fontSize: CGFloat) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let rect = CGRect(x: origin.x, y: origin.y, width: textSize.width + 28, height: textSize.height + 14)
        let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
        bg.setFill()
        path.fill()
        (text as NSString).draw(at: CGPoint(x: origin.x + 14, y: origin.y + 7), withAttributes: [
            .font: font,
            .foregroundColor: fg
        ])
    }

    // MARK: - CoreVideo / CoreMedia Helpers

    private func acquirePixelBuffer(size: CGSize) -> CVPixelBuffer? {
        if pixelBufferPool == nil || poolSize != size {
            poolSize = size
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
            var pool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
            pixelBufferPool = pool
        }

        guard let pool = pixelBufferPool else { return nil }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        return status == kCVReturnSuccess ? buffer : nil
    }

    private func wrapIntoSampleBuffer(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) -> CMSampleBuffer? {
        var formatDesc: CMVideoFormatDescription?
        let fmtStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDesc
        )
        guard fmtStatus == noErr, let format = formatDesc else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 2),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let buffer = sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return buffer
    }
}
