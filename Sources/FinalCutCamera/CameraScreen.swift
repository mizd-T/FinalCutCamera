import SwiftUI
import UIKit

private enum CameraSheet: String, Identifiable {
    case controls
    case media
    case settings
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

                    // Monitor overlay image spans the full portrait preview.
                    // Landscape draws it inside its viewfinder instead; the
                    // histogram is positioned by each layout.
                    if !isLandscape && camera.monitorTools.needsOverlayImage {
                        MonitorOverlayView(model: camera.monitorModel)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                            .zIndex(1)
                    }

                    if isLandscape {
                        LandscapeCameraLayout(camera: camera) {
                            camera.refreshRecordings()
                            activeSheet = .media
                        }
                        .zIndex(1)
                    } else {
                        PortraitCameraLayout(
                            camera: camera,
                            safeAreaInsets: geometry.safeAreaInsets,
                            onOpenMedia: {
                                camera.refreshRecordings()
                                activeSheet = .media
                            },
                            onOpenControls: { section in
                                selectedControl = section
                                activeSheet = .controls
                            },
                            onOpenSettings: {
                                activeSheet = .settings
                            }
                        )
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
            case .settings:
                PortraitSettingsView(camera: camera)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            }
        }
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
}

#Preview {
    CameraScreen()
}
