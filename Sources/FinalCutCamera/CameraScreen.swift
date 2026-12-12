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
        // NOTE: do not apply .ignoresSafeArea() to this GeometryReader —
        // that zeroes geometry.safeAreaInsets, which previously left the
        // portrait pills hidden behind the Dynamic Island. Instead the
        // reader respects the safe area (so insets are real) and the
        // canvas below is explicitly sized to the full screen and offset
        // back to the screen corner, keeping the preview full-bleed.
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let fullSize = CGSize(
                width: geometry.size.width + insets.leading + insets.trailing,
                height: geometry.size.height + insets.top + insets.bottom
            )
            let isLandscape = fullSize.width > fullSize.height
            // Reserve compact side gutters so the 16:9 preview grows to the
            // reference proportions while remaining centered between the rails.
            let leftRailWidth = min(max(fullSize.height * 0.21, 72), 90)
            let rightRailWidth = min(max(fullSize.height * 0.21, 72), 90)
            let landscapeViewfinderWidth = max(
                0,
                fullSize.width - leftRailWidth - rightRailWidth - 32
            )
            let landscapeViewfinderHeight = max(0, fullSize.height - 24)
            let landscapePreviewHeight = min(
                landscapeViewfinderHeight,
                landscapeViewfinderWidth * 9 / 16
            )
            let landscapePreviewWidth = landscapePreviewHeight * 16 / 9
            let landscapePreviewCenterX = fullSize.width / 2
                + (leftRailWidth - rightRailWidth) / 2
            // Portrait preview is an inset rounded card on black, per
            // Apple's layout; geometry is shared with the portrait
            // chrome so overlays and controls line up with the card.
            let portraitPreviewRect = PortraitPreviewGeometry.previewRect(
                fullSize: fullSize,
                safeAreaInsets: insets
            )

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
                            width: isLandscape ? landscapePreviewWidth : portraitPreviewRect.width,
                            height: isLandscape ? landscapePreviewHeight : portraitPreviewRect.height
                        )
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: isLandscape
                                    ? 15
                                    : PortraitPreviewGeometry.cornerRadius,
                                style: .continuous
                            )
                        )
                        .position(
                            x: isLandscape ? landscapePreviewCenterX : portraitPreviewRect.midX,
                            y: isLandscape ? fullSize.height / 2 : portraitPreviewRect.midY
                        )
                        .contentShape(
                            RoundedRectangle(
                                cornerRadius: isLandscape
                                    ? 15
                                    : PortraitPreviewGeometry.cornerRadius,
                                style: .continuous
                            )
                        )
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

                    // Monitor overlay image matches the portrait preview
                    // card exactly (same rect + corner clip), so peaking /
                    // zebra / false color align with the preview content.
                    // Landscape draws it inside its viewfinder instead; the
                    // histogram is positioned by each layout.
                    if !isLandscape && camera.monitorTools.needsOverlayImage {
                        MonitorOverlayView(model: camera.monitorModel)
                            .frame(
                                width: portraitPreviewRect.width,
                                height: portraitPreviewRect.height
                            )
                            .clipShape(
                                RoundedRectangle(
                                    cornerRadius: PortraitPreviewGeometry.cornerRadius,
                                    style: .continuous
                                )
                            )
                            .position(
                                x: portraitPreviewRect.midX,
                                y: portraitPreviewRect.midY
                            )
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
                            safeAreaInsets: insets,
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
            // Full-screen canvas: sized to the whole display and shifted
            // from the safe-area origin back to the screen corner. Layouts
            // receive the real insets and pad their controls accordingly.
            .frame(width: fullSize.width, height: fullSize.height)
            .offset(x: -insets.leading, y: -insets.top)
            .background(Color.black.ignoresSafeArea())
            // Anchor the oversized canvas to the reader's top-leading
            // corner so the offset math above is exact.
            .frame(
                width: geometry.size.width,
                height: geometry.size.height,
                alignment: .topLeading
            )
        }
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
