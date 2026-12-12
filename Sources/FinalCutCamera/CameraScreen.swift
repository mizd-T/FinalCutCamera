import SwiftUI
import UIKit

private enum CameraSheet: String, Identifiable {
    case controls
    case media
    case settings
    case format
    var id: String { rawValue }
}

struct CameraScreen: View {
    @StateObject private var camera = CameraSession()
    @State private var activeSheet: CameraSheet?
    @State private var selectedControl: CameraControlSection = .exposure
    @State private var isZooming = false
    @State private var zoomAtGestureStart = 1.0
    @State private var pendingLandscapeZoomFactor: Double?
    /// Focus reticle in full-screen canvas coordinates.
    @State private var reticlePoint: CGPoint?
    @State private var reticleID = 0
    @State private var reticleIsLandscape = false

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
            let previewRect = isLandscape
                ? CGRect(
                    x: landscapePreviewCenterX - landscapePreviewWidth / 2,
                    y: fullSize.height / 2 - landscapePreviewHeight / 2,
                    width: landscapePreviewWidth,
                    height: landscapePreviewHeight
                )
                : portraitPreviewRect

            ZStack {
                Color.black.ignoresSafeArea()

                if camera.authorizationGranted {
                    // Keep exactly one preview UIView alive across orientation
                    // changes. Only its frame changes; the capture session and
                    // AVCaptureVideoPreviewLayer are not recreated.
                    CameraPreview(
                        session: camera.session,
                        onTap: { devicePoint, layerPoint in
                            showReticle(at: layerPoint, in: previewRect, isLandscape: isLandscape)
                            camera.handlePreviewTap(at: devicePoint)
                        },
                        onLongPress: { devicePoint, layerPoint in
                            showReticle(at: layerPoint, in: previewRect, isLandscape: isLandscape)
                            camera.lockAEAF(at: devicePoint)
                        },
                        onTwoFingerTap: { camera.toggleOverlaysVisibility() },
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
                    if !isLandscape && camera.overlaysVisible && camera.monitorTools.needsOverlayImage {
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
                            },
                            onOpenFormat: {
                                activeSheet = .format
                            }
                        )
                        .zIndex(1)
                    }
                    if let reticlePoint, reticleIsLandscape == isLandscape {
                        FocusReticleView(isLocked: camera.aeAfLocked)
                            .id(reticleID)
                            .position(reticlePoint)
                            .allowsHitTesting(false)
                            .zIndex(5)
                    }

                    if camera.aeAfLocked {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("AE/AF 锁定")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .position(
                            x: previewRect.midX,
                            y: previewRect.minY + 24
                        )
                        .allowsHitTesting(false)
                        .zIndex(5)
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
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            case .settings:
                PortraitSettingsView(camera: camera)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            case .format:
                FormatQuickSettingsView(camera: camera)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(24)
            }
        }
    }

    private func showReticle(at layerPoint: CGPoint, in previewRect: CGRect, isLandscape: Bool) {
        reticlePoint = CGPoint(
            x: previewRect.minX + layerPoint.x,
            y: previewRect.minY + layerPoint.y
        )
        reticleIsLandscape = isLandscape
        reticleID += 1
        let shownID = reticleID
        // The reticle fades out unless AE/AF lock keeps it pinned.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            if reticleID == shownID && !camera.aeAfLocked {
                reticlePoint = nil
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


/// Yellow corner-bracket focus reticle: appears large, shrinks onto
/// the tapped point, and stays pinned while AE/AF is locked.
private struct FocusReticleView: View {
    let isLocked: Bool
    @State private var scale: CGFloat = 1.45
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { corner in
                ReticleCorner()
                    .stroke(Color.yellow, lineWidth: 2)
                    .frame(width: 18, height: 18)
                    .rotationEffect(.degrees(Double(corner) * 90))
                    .offset(
                        x: (corner == 0 || corner == 3) ? -27 : 27,
                        y: corner < 2 ? -27 : 27
                    )
            }
            Circle()
                .fill(Color.yellow)
                .frame(width: 4, height: 4)
        }
        .frame(width: 72, height: 72)
        .scaleEffect(scale)
        .opacity(opacity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.18)) {
                scale = 1
                opacity = 1
            }
        }
        .onChange(of: isLocked) { _, locked in
            if !locked {
                withAnimation(.easeOut(duration: 0.25)) {
                    opacity = 0
                }
            }
        }
    }
}

private struct ReticleCorner: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
