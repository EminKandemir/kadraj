import AVFoundation
import CoachCore
import CoreImage
import CoreMotion
import ImageIO
import Photos
import QuartzCore
import UIKit

/// What the coach overlay draws. Rects are in units of the visible picture area, screen orientation.
final class CoachState: ObservableObject {
    @Published var subject: CGRect?
    @Published var target: CGRect?
    @Published var hint: CoachHint = .findSubject
    @Published var isAligned = false
}

/// How the phone is held, for the level line and for turning labels upright.
final class LevelState: ObservableObject {
    @Published var roll: Double?
    @Published var tilt: Double?
    @Published var turns = 0
}

final class CameraModel: NSObject, ObservableObject {
    enum Status: Equatable {
        case starting
        case running
        case denied
        case failed(String)
    }

    @Published private(set) var status: Status = .starting
    @Published private(set) var zoomSteps: [CGFloat] = [1]
    @Published private(set) var zoom: CGFloat = 1
    @Published var aspect: AspectOption = .threeFour {
        didSet { syncVisibleRect() }
    }
    @Published var frameStyle: FrameStyle = .none
    @Published private(set) var lastPhoto: UIImage?
    @Published private(set) var isCapturing = false
    @Published private(set) var shutterBlink = false
    @Published private(set) var focusPoint: CGPoint?
    @Published var notice: String?

    let coach = CoachState()
    let level = LevelState()
    let session = AVCaptureSession()

    #if targetEnvironment(simulator)
    let isDemo = true
    #else
    let isDemo = false
    #endif

    private let sessionQueue = DispatchQueue(label: "kadraj.session")
    private let analysisQueue = DispatchQueue(label: "kadraj.analysis", qos: .userInitiated)
    private let renderQueue = DispatchQueue(label: "kadraj.render", qos: .userInitiated)

    // Session queue.
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var zoomMultiplier: CGFloat = 1
    private var maxDisplayZoom: CGFloat = 1
    private var configured = false
    private var pending: [Int64: (AspectOption, FrameStyle)] = [:]

    // Main queue.
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var requestingAccess = false
    private var focusToken = 0
    private var demoTimer: Timer?
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    // Analysis queue.
    private let detector = SubjectDetector()
    private var smoother = SubjectSmoother()
    private let engine = CoachEngine()
    private var lastAdvice: Advice?
    private var lastAnalysis: CFTimeInterval = 0
    private var visibleRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var attitude = DeviceAttitude(turns: 0, tilt: nil, roll: nil)
    private var gravity: (x: Double, y: Double, z: Double)?

    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let ciContext = CIContext()

    override init() {
        super.init()
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.underlyingQueue = analysisQueue
    }

    // MARK: - Lifecycle

    func start() {
        if isDemo {
            startDemo()
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            beginSession()
        case .notDetermined:
            guard !requestingAccess else { return }
            requestingAccess = true
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.requestingAccess = false
                    if granted {
                        self.beginSession()
                    } else {
                        self.status = .denied
                    }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        demoTimer?.invalidate()
        demoTimer = nil
        motion.stopDeviceMotionUpdates()
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func beginSession() {
        startMotion()
        sessionQueue.async {
            if !self.configured {
                self.configure()
            }
            guard self.configured else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.status = .running
                self.applyPreviewRotation()
            }
        }
    }

    func attach(previewLayer: AVCaptureVideoPreviewLayer) {
        self.previewLayer = previewLayer
        applyPreviewRotation()
    }

    /// The UI is locked to portrait, so the preview is always turned by 90 degrees.
    private func applyPreviewRotation() {
        guard let connection = previewLayer?.connection else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    // MARK: - Configuration (session queue)

    private func configure() {
        guard let camera = Self.backCamera() else {
            fail("Arka kamera bulunamadı.")
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
            session.commitConfiguration()
            fail("Kamera açılamadı.")
            return
        }
        session.addInput(input)

        guard session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            fail("Fotoğraf çıkışı eklenemedi.")
            return
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
        // Largest photo size up to about 24 MP; 48 MP makes every shot slow.
        let sizes = camera.activeFormat.supportedMaxPhotoDimensions.filter { $0.width <= 6000 }
        if let best = sizes.max(by: { $0.width < $1.width }) {
            photoOutput.maxPhotoDimensions = best
        }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: analysisQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            if let connection = videoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        session.commitConfiguration()

        device = camera
        rotationCoordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)

        // On a camera with an ultra-wide lens, zoom factor 1 is that lens; the main lens is shown as 1x.
        let switchOvers = camera.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        let hasUltraWide = camera.deviceType == .builtInTripleCamera || camera.deviceType == .builtInDualWideCamera
        if hasUltraWide, let first = switchOvers.first, first > 0 {
            zoomMultiplier = 1 / first
        }
        maxDisplayZoom = min(camera.maxAvailableVideoZoomFactor * zoomMultiplier, 15)

        var steps: [CGFloat] = [camera.minAvailableVideoZoomFactor * zoomMultiplier, 1, 2]
        steps.append(contentsOf: switchOvers.map { $0 * zoomMultiplier })
        if let tele = switchOvers.last.map({ $0 * zoomMultiplier }), tele > 2 {
            steps.append(tele * 2)
        }
        let limit = maxDisplayZoom
        let unique = Set(steps.map { ($0 * 10).rounded() / 10 }.filter { $0 > 0 && $0 <= limit })
        let ordered = unique.sorted()

        let startFactor = min(max(1 / zoomMultiplier, camera.minAvailableVideoZoomFactor),
                              camera.maxAvailableVideoZoomFactor)
        if (try? camera.lockForConfiguration()) != nil {
            camera.videoZoomFactor = startFactor
            camera.isSubjectAreaChangeMonitoringEnabled = true
            camera.unlockForConfiguration()
        }
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(subjectAreaChanged),
                                               name: AVCaptureDevice.subjectAreaDidChangeNotification,
                                               object: camera)
        configured = true
        let shown = startFactor * zoomMultiplier
        DispatchQueue.main.async {
            self.zoomSteps = ordered.isEmpty ? [1] : ordered
            self.zoom = shown
        }
    }

    private static func backCamera() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera
        ]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back)
        for type in types {
            if let match = discovery.devices.first(where: { $0.deviceType == type }) {
                return match
            }
        }
        return nil
    }

    private func fail(_ text: String) {
        DispatchQueue.main.async {
            self.status = .failed(text)
        }
    }

    // MARK: - Zoom and focus

    /// Sets the zoom as shown to the user (1 = main lens).
    func setZoom(_ display: CGFloat) {
        sessionQueue.async {
            guard let device = self.device else { return }
            let wanted = min(display, self.maxDisplayZoom) / self.zoomMultiplier
            let factor = min(max(wanted, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = factor
            device.unlockForConfiguration()
            let shown = factor * self.zoomMultiplier
            DispatchQueue.main.async {
                self.zoom = shown
            }
        }
    }

    /// `layerPoint` is in the preview's own coordinates, `devicePoint` in the camera's.
    func focus(layerPoint: CGPoint, devicePoint: CGPoint) {
        focusPoint = layerPoint
        focusToken += 1
        let token = focusToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if self.focusToken == token {
                self.focusPoint = nil
            }
        }
        sessionQueue.async {
            self.applyFocus(at: devicePoint, locked: true)
        }
    }

    @objc private func subjectAreaChanged() {
        sessionQueue.async {
            self.applyFocus(at: CGPoint(x: 0.5, y: 0.5), locked: false)
        }
    }

    private func applyFocus(at point: CGPoint, locked: Bool) {
        guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
        if device.isFocusPointOfInterestSupported {
            device.focusPointOfInterest = point
        }
        let focusMode: AVCaptureDevice.FocusMode = locked ? .autoFocus : .continuousAutoFocus
        if device.isFocusModeSupported(focusMode) {
            device.focusMode = focusMode
        }
        if device.isExposurePointOfInterestSupported {
            device.exposurePointOfInterest = point
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            device.exposureMode = .continuousAutoExposure
        }
        device.unlockForConfiguration()
    }

    // MARK: - Capture

    func capture() {
        if isDemo || isCapturing || status != .running {
            return
        }
        isCapturing = true
        let aspect = self.aspect
        let style = self.frameStyle
        sessionQueue.async {
            guard self.configured, let connection = self.photoOutput.connection(with: .video) else {
                DispatchQueue.main.async { self.isCapturing = false }
                return
            }
            // Turn the photo so it is upright however the phone is held.
            if let angle = self.rotationCoordinator?.videoRotationAngleForHorizonLevelCapture,
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            settings.flashMode = .off
            self.pending[settings.uniqueID] = (aspect, style)
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func finishPhoto(data: Data, aspect: AspectOption, style: FrameStyle) {
        var output = data
        var shown: CIImage?
        if let source = CIImage(data: data, options: [.applyOrientationProperty: true]) {
            shown = source
            if style != .none || aspect != .threeFour {
                let crop = CropMath.centerCrop(size: source.extent.size, option: aspect)
                    .offsetBy(dx: source.extent.minX, dy: source.extent.minY)
                let framed = FrameRenderer.render(source.cropped(to: crop), style: style, date: Date())
                    .settingProperties([:])
                let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
                if let colorSpace = CGColorSpace(name: CGColorSpace.displayP3),
                   let heif = ciContext.heifRepresentation(of: framed,
                                                           format: .RGBA8,
                                                           colorSpace: colorSpace,
                                                           options: [quality: 0.93]) {
                    output = heif
                    shown = framed
                }
            }
        }
        let preview = shown.flatMap { self.previewImage($0) }
        save(output) { saved in
            DispatchQueue.main.async {
                if let preview {
                    self.lastPhoto = preview
                }
                if !saved {
                    self.notice = "Fotoğraf kaydedilemedi. Ayarlar'dan Fotoğraflar iznini aç."
                }
            }
        }
    }

    private func previewImage(_ image: CIImage) -> UIImage? {
        let longest = max(image.extent.width, image.extent.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 1800 / longest)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let rendered = ciContext.createCGImage(scaled, from: scaled.extent.integral) else { return nil }
        return UIImage(cgImage: rendered)
    }

    private func save(_ data: Data, completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(false)
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }, completionHandler: { saved, _ in
                completion(saved)
            })
        }
    }

    // MARK: - Coach (analysis queue)

    private func syncVisibleRect() {
        let rect = CropMath.visibleRect(ratio: aspect.portraitRatio)
        analysisQueue.async {
            self.visibleRect = rect
        }
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
            guard let self, let raw = data?.gravity else { return }
            let last = self.gravity ?? (x: raw.x, y: raw.y, z: raw.z)
            let blend = 0.25
            let smooth = (x: last.x + (raw.x - last.x) * blend,
                          y: last.y + (raw.y - last.y) * blend,
                          z: last.z + (raw.z - last.z) * blend)
            self.gravity = smooth
            self.updateAttitude(AttitudeMath.attitude(gx: smooth.x, gy: smooth.y, gz: smooth.z,
                                                      previousTurns: self.attitude.turns))
        }
    }

    private func updateAttitude(_ next: DeviceAttitude) {
        attitude = next
        let roll = next.roll.map { ($0 * 5).rounded() / 5 }
        let tilt = next.tilt.map { ($0 * 5).rounded() / 5 }
        let turns = next.turns
        DispatchQueue.main.async {
            if self.level.roll != roll { self.level.roll = roll }
            if self.level.tilt != tilt { self.level.tilt = tilt }
            if self.level.turns != turns { self.level.turns = turns }
        }
    }

    /// `detection` is in units of the full 3:4 frame, screen orientation.
    private func analyze(_ detection: Subject?, at time: CFTimeInterval) {
        var visible: Subject?
        if let detection, let rect = CropMath.normalize(detection.rect, in: visibleRect) {
            visible = Subject(rect: rect, kind: detection.kind)
        }
        let steady = smoother.update(visible, at: time)
        let turns = attitude.turns
        let upright = steady.map { Subject(rect: Upright.rect($0.rect, turns: turns), kind: $0.kind) }
        let advice = engine.advise(subject: upright, tilt: attitude.tilt, previous: lastAdvice)
        lastAdvice = advice
        let subjectRect = steady?.rect
        let targetRect = advice.target.map { Upright.screenRect($0, turns: turns) }
        DispatchQueue.main.async {
            if advice.isAligned && !self.coach.isAligned {
                self.haptic.impactOccurred()
            }
            if self.coach.subject != subjectRect { self.coach.subject = subjectRect }
            if self.coach.target != targetRect { self.coach.target = targetRect }
            if self.coach.hint != advice.hint { self.coach.hint = advice.hint }
            if self.coach.isAligned != advice.isAligned { self.coach.isAligned = advice.isAligned }
        }
    }

    // MARK: - Demo (simulator has no camera)

    private func startDemo() {
        status = .running
        zoomSteps = [0.5, 1, 2, 4, 8]
        zoom = 1
        guard demoTimer == nil else { return }
        let began = CACurrentMediaTime()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = CACurrentMediaTime()
            let elapsed = now - began
            // A person drifting from the right edge toward the left third line, phone slowly levelling.
            let progress = min(elapsed / 6, 1)
            let x = 0.62 - 0.39 * progress
            let fake = Subject(rect: CGRect(x: x, y: 0.2, width: 0.2, height: 0.6), kind: .person)
            let tiltDegrees = 6 * (1 - progress)
            let radians = tiltDegrees * Double.pi / 180
            self.analysisQueue.async {
                self.updateAttitude(AttitudeMath.attitude(gx: sin(radians), gy: -cos(radians), gz: 0,
                                                          previousTurns: 0))
                self.analyze(fake, at: now)
            }
        }
    }
}

// MARK: - Camera frames

extension CameraModel: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - lastAnalysis >= 0.1, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now
        analyze(detector.detect(in: buffer), at: now)
    }
}

// MARK: - Photos

extension CameraModel: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        DispatchQueue.main.async {
            self.shutterBlink = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                self.shutterBlink = false
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let identifier = photo.resolvedSettings.uniqueID
        let data = error == nil ? photo.fileDataRepresentation() : nil
        sessionQueue.async {
            let choice = self.pending.removeValue(forKey: identifier)
            DispatchQueue.main.async {
                self.isCapturing = false
                if data == nil {
                    self.notice = "Fotoğraf çekilemedi."
                }
            }
            guard let data else { return }
            let aspect = choice?.0 ?? .threeFour
            let style = choice?.1 ?? .none
            self.renderQueue.async {
                self.finishPhoto(data: data, aspect: aspect, style: style)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        guard error != nil else { return }
        let identifier = resolvedSettings.uniqueID
        sessionQueue.async {
            // Still pending means no photo was delivered for this capture.
            if self.pending.removeValue(forKey: identifier) != nil {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.notice = "Fotoğraf çekilemedi."
                }
            }
        }
    }
}
