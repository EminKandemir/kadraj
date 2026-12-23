import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// The live camera picture. Handles tap to focus, pinch to zoom and the volume buttons as shutter.
final class PreviewUIView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // The layer class above guarantees the type.
        layer as! AVCaptureVideoPreviewLayer
    }

    var onTap: ((_ layerPoint: CGPoint, _ devicePoint: CGPoint) -> Void)?
    var onPinchBegan: (() -> Void)?
    var onPinchChanged: ((_ scale: CGFloat) -> Void)?
    var onShutter: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        let buttons = AVCaptureEventInteraction { [weak self] event in
            if event.phase == .ended {
                self?.onShutter?()
            }
        }
        addInteraction(buttons)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        onTap?(point, previewLayer.captureDevicePointConverted(fromLayerPoint: point))
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            onPinchBegan?()
        case .changed:
            onPinchChanged?(recognizer.scale)
        default:
            break
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let model: CameraModel

    final class Coordinator {
        var pinchStart: CGFloat = 1
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = model.session
        model.attach(previewLayer: view.previewLayer)

        let coordinator = context.coordinator
        view.onTap = { [weak model] layerPoint, devicePoint in
            model?.focus(layerPoint: layerPoint, devicePoint: devicePoint)
        }
        view.onPinchBegan = { [weak model] in
            coordinator.pinchStart = model?.zoom ?? 1
        }
        view.onPinchChanged = { [weak model] scale in
            model?.setZoom(coordinator.pinchStart * scale)
        }
        view.onShutter = { [weak model] in
            model?.capture()
        }
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}
