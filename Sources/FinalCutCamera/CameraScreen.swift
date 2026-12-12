import SwiftUI
import UIKit

private enum CameraSheet: String, Identifiable {
    case controls
    case media
    var id: String { rawValue }
}

struct CameraScreen: View {
    @StateObject private var camera = CameraSession()
    @State private var activeSheet: CameraSheet?
    @State private var selectedControl: CameraControlSection = .exposure
    @State private var isZooming = false
    @State private var zoomAtGestureStart = 1.0
    @State private var pendingLandscapeZoomFactor: Double?

    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height
            // Reserve compact side gutters so the 16:9 preview grows to the
            // reference proportions while remaining centered between the rails.
            let leftRailWidth = min(max(geometry.size.height * 0.21, 72), 90)
            let rightRailWidth = min(max(geometry.size.height * 0.21, 72), 90)
            let landscapeViewfinderWidth = max(
                0,
                geometry.size.width - leftRailWidth - rightRailWidth - 32
            )
            let landscapeViewfinderHeight = max(0, geometry.size.height - 24)
            let landscapePreviewHeight = min(
                landscapeViewfinderHeight,
                landscapeViewfinderWidth * 9 / 16
            )
            let landscapePreviewWidth = landscapePreviewHeight * 16 / 9
            let landscapePreviewCenterX = geometry.size.width / 2
                + (leftRailWidth - rightRailWidth) / 2

            ZStack {
                Color.black.ignoresSafeArea()

                if camera.authorizationGranted {
                    // Keep exactly one preview UIView alive across orientation
                    // changes. Only its frame changes; the capture session and
                    // AVCaptureVideoPreviewLayer are not recreated.
                    CameraPreview(
                        session: camera.session,
                        onFocus: camera.focus(at:),
                        onRotationAngleChange: { camera.setMonitorRotationAngle($0) }
                    )
                        .frame(
                            width: isLandscape ? landscapePreviewWidth : geometry.size.width,
                            height: isLandscape ? landscapePreviewHeight : geometry.size.height
                        )
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: isLandscape ? 15 : 0,
                                style: .continuous
                            )
                        )
                        .position(
                            x: isLandscape ? landscapePreviewCenterX : geometry.size.width / 2,
                            y: geometry.size.height / 2
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            MagnificationGesture()
                                .onChanged { scale in
                                    if !isZooming {
                                        zoomAtGestureStart = camera.zoomFactor
                                        isZooming = true
                                    }

                                    let nextZoom = zoomAtGestureStart * scale
                                    if isLandscape {
                                        pendingLandscapeZoomFactor = nextZoom
                                    } else {
                                        camera.setZoomFactor(nextZoom)
                                    }
                                }
                                .onEnded { _ in
                                    if isLandscape, let finalZoom = pendingLandscapeZoomFactor {
                                        camera.setZoomFactor(finalZoom)
                                    }
                                    pendingLandscapeZoomFactor = nil
                                    isZooming = false
                                }
                        )
                        .zIndex(0)

                    // Portrait has no monitor panel yet (stage 2), but tools
                    // switched on in landscape keep working after rotation.
                    // Landscape draws these inside its viewfinder instead.
                    if !isLandscape && camera.monitorTools.needsOverlayImage {
                        MonitorOverlayView(model: camera.monitorModel)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                            .zIndex(1)
                    }

                    if !isLandscape && camera.monitorTools.contains(.histogram) {
                        HistogramView(model: camera.monitorModel)
                            .frame(width: 152, height: 86)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .padding(.leading, 16)
                            .padding(.bottom, 132)
                            .zIndex(1)
                    }

                    if isLandscape {
                        LandscapeCameraLayout(camera: camera) {
                            camera.refreshRecordings()
                            activeSheet = .media
                        }
                        .zIndex(1)
                    } else {
                        portraitCamera(in: geometry)
                            .zIndex(1)
                    }
                } else {
                    permissionView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task { await camera.requestAccessAndStart() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .controls:
                CameraControlsView(camera: camera, initialSection: selectedControl)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            case .media:
                MediaLibraryView(camera: camera)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            }
        }
    }

    private func portraitCamera(in geometry: GeometryProxy) -> some View {
        // Keep the app canvas full-screen. The camera sensor's native aspect
        // ratio must never size the root SwiftUI preview container.
        GeometryReader { canvas in
            ZStack {
                VStack(spacing: 0) {
                    topBar
                        .padding(.top, max(geometry.safeAreaInsets.top, 8) + 6)

                    Spacer(minLength: 12)

                    if camera.lensOptions.count > 1 {
                        lensSelector
                            .padding(.bottom, 18)
                    }

                    Spacer(minLength: 8)
                    bottomBar
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom, 8) + 8)
                }
                .padding(.horizontal, 18)
                .frame(width: canvas.size.width, height: canvas.size.height)
            }
            .frame(width: canvas.size.width, height: canvas.size.height)
            .clipped()
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
    }

    private var permissionView: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
            Text(camera.status)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.8))
            Button("打开系统设置") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
            .buttonStyle(.bordered)
            .tint(.white)
        }
        .padding(30)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            roundButton("square.stack.3d.up") {
                camera.refreshRecordings()
                activeSheet = .media
            }
            .accessibilityLabel("媒体库")

            Spacer(minLength: 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    statusIndicator(title: "曝光", value: exposureSummary, section: .exposure)
                    statusIndicator(title: "白平衡", value: String(format: "%.0f K", camera.whiteBalanceKelvin), section: .whiteBalance)
                    statusIndicator(title: "对焦", value: camera.focusMode == .automatic ? "自动" : "手动", section: .focus)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: 220)

            Spacer(minLength: 4)

            roundButton("slider.horizontal.3") {
                selectedControl = .exposure
                activeSheet = .controls
            }
            .accessibilityLabel("调整")

            roundButton("camera.rotate") {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)
            .accessibilityLabel("切换摄像头")
        }
    }

    private var exposureSummary: String {
        let shutter = camera.shutterSeconds > 0
            ? "1/\(Int((1 / camera.shutterSeconds).rounded()))"
            : "—"
        return "ISO \(Int(camera.iso.rounded())) · \(shutter)"
    }

    private func statusIndicator(title: String, value: String, section: CameraControlSection) -> some View {
        Button {
            selectedControl = section
            activeSheet = .controls
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                Text(value)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var formatSummary: String {
        guard let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID }) else {
            return "\(camera.frameRate) fps"
        }
        let resolution = option.width >= 3800 ? "4K" : (option.width >= 1900 ? "1080p" : "\(option.width)×\(option.height)")
        return "\(resolution)  ·  \(camera.frameRate) fps"
    }

    private var lensSelector: some View {
        HStack(spacing: 18) {
            ForEach(camera.lensOptions) { lens in
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    Text(lens.title)
                        .font(.system(size: 13, weight: camera.selectedLensID == lens.id ? .bold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(camera.selectedLensID == lens.id ? .yellow : .white.opacity(0.72))
                        .frame(minWidth: 40, minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .background(.black.opacity(0.58), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            Button {
                camera.refreshRecordings()
                activeSheet = .media
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 23, weight: .medium))
                        .frame(height: 28)
                    Text("媒体")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("媒体库")

            Spacer()

            Button {
                if camera.isRecording {
                    camera.stopRecording()
                } else {
                    Task { await camera.startRecording() }
                }
            } label: {
                Circle()
                    .stroke(.white, lineWidth: 4)
                    .frame(width: 78, height: 78)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(.red)
                                .frame(width: 27, height: 27)
                        } else {
                            Circle()
                                .fill(.red)
                                .frame(width: 62, height: 62)
                        }
                    }
            }
            .disabled(!camera.isRunning)
            .opacity(camera.isRunning ? 1 : 0.45)
            .accessibilityLabel(camera.isRecording ? "停止录制" : "开始录制")

            Spacer()

            Button {
                selectedControl = .format
                activeSheet = .controls
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 23, weight: .medium))
                        .frame(height: 28)
                    Text("调整")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("录制设置")
        }
        .padding(.horizontal, 7)
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.46), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    CameraScreen()
}
