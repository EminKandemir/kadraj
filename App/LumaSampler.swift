import CoachCore
import CoreGraphics
import CoreVideo

/// Samples the brightness plane of a camera frame for the light warning.
enum LumaSampler {
    /// `visible` and `subject` are normalized with the origin at the top-left of the
    /// portrait frame. Returns nil for a frame that is not in the expected layout.
    static func stats(in buffer: CVPixelBuffer, visible: CGRect, subject: CGRect?) -> LumaStats? {
        guard CVPixelBufferGetPlaneCount(buffer) >= 1 else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        // Only the portrait layout matches the normalized rects.
        guard width > 0, height > width, rowBytes >= width else { return nil }
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        func bounds(_ rect: CGRect) -> (x0: Int, x1: Int, y0: Int, y1: Int) {
            let x0 = min(max(Int(rect.minX * CGFloat(width)), 0), width)
            let x1 = min(max(Int(rect.maxX * CGFloat(width)), 0), width)
            let y0 = min(max(Int(rect.minY * CGFloat(height)), 0), height)
            let y1 = min(max(Int(rect.maxY * CGFloat(height)), 0), height)
            return (x0, x1, y0, y1)
        }

        let area = bounds(visible)
        // The whole box marks what is not background; its middle is the subject itself.
        let box = subject.map { bounds($0) }
        let core = subject.map { bounds($0.insetBy(dx: $0.width * 0.2, dy: $0.height * 0.2)) }

        let step = 8
        var count = 0
        var sum = 0
        var bright = 0
        var dark = 0
        var boxCount = 0
        var boxSum = 0
        var coreCount = 0
        var coreSum = 0

        var y = area.y0
        while y < area.y1 {
            let row = pixels + y * rowBytes
            var x = area.x0
            while x < area.x1 {
                let value = Int(row[x])
                count += 1
                sum += value
                if value >= 245 {
                    bright += 1
                } else if value <= 12 {
                    dark += 1
                }
                if let box, x >= box.x0, x < box.x1, y >= box.y0, y < box.y1 {
                    boxCount += 1
                    boxSum += value
                    if let core, x >= core.x0, x < core.x1, y >= core.y0, y < core.y1 {
                        coreCount += 1
                        coreSum += value
                    }
                }
                x += step
            }
            y += step
        }
        guard count > 0 else { return nil }

        var subjectMean: Double?
        var backgroundMean: Double?
        let outside = count - boxCount
        if coreCount >= 30, outside >= 30 {
            subjectMean = Double(coreSum) / Double(coreCount)
            backgroundMean = Double(sum - boxSum) / Double(outside)
        }
        return LumaStats(mean: Double(sum) / Double(count),
                         subjectMean: subjectMean,
                         backgroundMean: backgroundMean,
                         brightFraction: Double(bright) / Double(count),
                         darkFraction: Double(dark) / Double(count))
    }
}
