import CoachCore
import SwiftUI
import UIKit

/// The whole camera: live coach, scene scan, outer frames and the shutter.
public struct CameraScreen: View {
    @StateObject private var model = CameraModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showReview = false
    @State private var showCoach = true
    private let onClose: (() -> Void)?

    /// Pass `onClose` when the camera is one section of a larger app: a close button
    /// appears, the camera is stopped and the closure is called.
    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.status {
            case .denied:
                PermissionView()
            case .failed(let text):
                Text(text)
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(32)
            case .starting, .running:
                content
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.start()
            } else if phase == .background {
                model.stop()
            }
        }
        .fullScreenCover(isPresented: $showReview) {
            ReviewView(image: model.lastPhoto)
        }
        // Outside the bars, so it is also there on the permission and error screens.
        .overlay(alignment: .topLeading) {
            if let onClose {
                Button {
                    UIApplication.shared.isIdleTimerDisabled = false
                    model.stop()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
            }
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
    }

    private var content: some View {
        VStack(spacing: 0) {
            aspectBar
                .frame(height: 44)
            cameraArea
                .layoutPriority(1)
            zoomBar
                .frame(height: 50)
            frameBar
                .frame(height: 38)
            shutterBar
                .frame(height: 96)
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.red.opacity(0.85)))
                    .padding(.top, 52)
                    .onTapGesture { model.notice = nil }
            }
        }
    }

    // MARK: - Bars

    private var aspectBar: some View {
        HStack(spacing: 6) {
            ForEach(AspectOption.allCases) { option in
                Chip(title: option.label, isSelected: model.aspect == option) {
                    model.aspect = option
                }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            Button {
                showCoach.toggle()
            } label: {
                Image(systemName: showCoach ? "viewfinder.circle.fill" : "viewfinder.circle")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(showCoach ? Palette.guide : Color.white.opacity(0.7))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)
        }
    }

    private var zoomBar: some View {
        let active = model.zoomSteps.last(where: { $0 <= model.zoom + 0.01 }) ?? model.zoomSteps.first ?? 1
        return HStack(spacing: 10) {
            ForEach(model.zoomSteps, id: \.self) { step in
                let isActive = step == active
                Button {
                    model.setZoom(step)
                } label: {
                    Text(isActive ? zoomLabel(model.zoom) + "×" : zoomLabel(step))
                        .font(.system(size: isActive ? 14 : 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(isActive ? Palette.guide : Color.white)
                        .frame(width: isActive ? 42 : 32, height: isActive ? 42 : 32)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.easeOut(duration: 0.15), value: active)
    }

    private var frameBar: some View {
        HStack(spacing: 6) {
            ForEach(FrameStyle.allCases) { style in
                Chip(title: style.label, isSelected: model.frameStyle == style) {
                    model.frameStyle = style
                }
            }
        }
    }

    private var shutterBar: some View {
        HStack {
            Button {
                if model.lastPhoto != nil {
                    showReview = true
                }
            } label: {
                thumbnail
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            ShutterButton(coach: model.coach, showsCoach: showCoach, isBusy: model.isCapturing) {
                model.capture()
            }
            .frame(maxWidth: .infinity)

            ScanButton(scan: model.scan) {
                model.scanScene()
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let photo = model.lastPhoto {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.6), lineWidth: 1)
                )
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.1))
                .frame(width: 52, height: 52)
        }
    }

    private func zoomLabel(_ value: CGFloat) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded < 1 {
            return String(format: ".%d", Int((rounded * 10).rounded()))
        }
        if rounded == rounded.rounded() {
            return String(format: "%d", Int(rounded))
        }
        return String(format: "%.1f", Double(rounded))
    }

    // MARK: - Camera

    private var cameraArea: some View {
        Color.black
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let size = geometry.size
                    let visible = CropMath.visibleRect(ratio: model.aspect.portraitRatio)
                    let crop = CGRect(x: visible.minX * size.width,
                                      y: visible.minY * size.height,
                                      width: visible.width * size.width,
                                      height: visible.height * size.height)
                    ZStack(alignment: .topLeading) {
                        if model.isDemo {
                            DemoBackdrop()
                        } else {
                            CameraPreview(model: model)
                        }

                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: size))
                            path.addRect(crop)
                        }
                        .fill(Color.black.opacity(0.72), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)

                        if showCoach {
                            CoachOverlay(coach: model.coach, level: model.level)
                                .frame(width: crop.width, height: crop.height)
                                .offset(x: crop.minX, y: crop.minY)
                                .allowsHitTesting(false)
                        }

                        ScanOverlay(scan: model.scan, level: model.level) {
                            model.dismissScan()
                        }
                        .frame(width: crop.width, height: crop.height)
                        .offset(x: crop.minX, y: crop.minY)

                        if let point = model.focusPoint {
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Palette.guide, lineWidth: 1.5)
                                .frame(width: 72, height: 72)
                                .position(point)
                                .allowsHitTesting(false)
                        }

                        if model.shutterBlink {
                            Color.black.allowsHitTesting(false)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: model.aspect)
                }
            }
            .clipped()
    }
}

// MARK: - Pieces

struct Chip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.black : Color.white)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(Capsule().fill(isSelected ? Palette.guide : Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

struct ShutterButton: View {
    @ObservedObject var coach: CoachState
    let showsCoach: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        let isAligned = showsCoach && coach.isAligned
        return Button(action: action) {
            ZStack {
                Circle()
                    .stroke(isAligned ? Palette.ready : Color.white, lineWidth: 4)
                    .frame(width: 74, height: 74)
                Circle()
                    .fill(isAligned ? Palette.ready : Color.white)
                    .frame(width: 60, height: 60)
                    .opacity(isBusy ? 0.4 : 1)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: isAligned)
    }
}

/// Starts a scene reading; shows a spinner while the model works.
struct ScanButton: View {
    @ObservedObject var scan: ScanState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(Palette.guide)
                        .frame(width: 50, height: 50)
                    if scan.phase == .working {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.black)
                    }
                }
                Text("Tara")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
        }
        .buttonStyle(.plain)
    }
}

/// Stand-in picture for the simulator, which has no camera.
struct DemoBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.16, green: 0.30, blue: 0.56),
                                Color(red: 0.86, green: 0.58, blue: 0.38),
                                Color(red: 0.14, green: 0.17, blue: 0.14)],
                       startPoint: .top,
                       endPoint: .bottom)
    }
}

struct PermissionView: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.fill")
                .font(.system(size: 40))
                .foregroundStyle(Palette.guide)
            Text("Kamera izni gerekli")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Kadraj önerileri için kameraya erişim ver.")
                .font(.system(size: 15, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            Button("Ayarlar'ı aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(.black)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Capsule().fill(Palette.guide))
        }
        .padding(32)
    }
}

struct ReviewView: View {
    let image: UIImage?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(.vertical, 70)
            }
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("Fotoğraflar'a kaydedildi")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(16)
        }
    }
}
