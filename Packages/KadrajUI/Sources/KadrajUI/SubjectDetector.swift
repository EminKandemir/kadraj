import CoachCore
import CoreGraphics
import CoreVideo
import ImageIO
import Vision

/// Finds the main subject of a camera frame on the device: a close face, a person,
/// or otherwise the most eye-catching object.
final class SubjectDetector {
    private let humanRequest: VNDetectHumanRectanglesRequest = {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        return request
    }()
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private let objectRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
    private let attentionRequest = VNGenerateAttentionBasedSaliencyImageRequest()

    /// Returns the subject in normalized units of the upright frame, origin at the top-left.
    func detect(in pixelBuffer: CVPixelBuffer) -> Subject? {
        // Frames normally arrive already turned to portrait; a landscape buffer is the raw sensor layout.
        let isLandscape = CVPixelBufferGetWidth(pixelBuffer) > CVPixelBufferGetHeight(pixelBuffer)
        let orientation: CGImagePropertyOrientation = isLandscape ? .right : .up
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])

        try? handler.perform([faceRequest, humanRequest])
        let faces = (faceRequest.results ?? []).map { Self.topLeft($0.boundingBox) }
        let people = (humanRequest.results ?? [])
            .filter { $0.confidence > 0.4 }
            .map { Self.topLeft($0.boundingBox) }

        let largestFace = faces.max { Self.area($0) < Self.area($1) }
        if let face = largestFace, face.height >= 0.2 {
            return Subject(rect: face, kind: .face)
        }
        if let person = people.max(by: { Self.area($0) < Self.area($1) }) {
            return Subject(rect: person, kind: .person)
        }
        if let face = largestFace {
            return Subject(rect: face, kind: .face)
        }

        try? handler.perform([objectRequest])
        if let rect = Self.salientRect(objectRequest.results?.first) {
            return Subject(rect: rect, kind: .object)
        }
        try? handler.perform([attentionRequest])
        if let rect = Self.salientRect(attentionRequest.results?.first) {
            return Subject(rect: rect, kind: .object)
        }
        return nil
    }

    private static func salientRect(_ observation: VNSaliencyImageObservation?) -> CGRect? {
        guard let objects = observation?.salientObjects, !objects.isEmpty else { return nil }
        let best = objects.max { $0.confidence < $1.confidence }
        return best.map { topLeft($0.boundingBox) }
    }

    /// Vision uses a bottom-left origin; the rest of the app uses top-left.
    private static func topLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }
}
