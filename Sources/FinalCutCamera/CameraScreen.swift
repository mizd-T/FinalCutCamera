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

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()

                if camera.authorizationGranted {
                    CameraPreview(session: camera.session, onFocus: camera.focus(at:))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .gesture(
                            MagnificationGesture()
                                .onChanged { scale in
                                    if !isZooming {
                                        zoomAtGestureStart = camera.zoomFactor
                                        isZooming = true
                                    }
                                    camera.setZoomFactor(zoomAtGestureStart * scale)
                                }
                                .onEnded { _ in isZooming = false }
                        )
                } else {
                    permissionView
                }

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, max(geometry.safeAreaInsets.top, 8) + 6)

                    Spacer(minLength: 12)

                    if camera.lensOptions.count > 1 {
                        lensSelector
                            .padding(.bottom, 18)
                    }

                    adjustmentRail
                        .padding(.bottom, 14)

                    bottomBar
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom, 8) + 8)
                }
                .padding(.horizontal, 18)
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
            HStack(spacing: 6) {
                Circle()
                    .fill(camera.isRecording ? Color.red : (camera.isRunning ? Color.green : Color.gray))
                    .frame(width: 6, height: 6)
                Text(camera.isRecording ? "REC" : (camera.isRunning ? "READY" : "CAMERA"))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.88))
            }
            .padding(.horizontal, 11)
            .frame(height: 38)
            .background(.black.opacity(0.42), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))

            Spacer(minLength: 8)

            Text(formatSummary)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background(.black.opacity(0.52), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 1))

            Spacer(minLength: 8)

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

    private var formatSummary: String {
        guard let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID }) else {
            return "\(camera.frameRate) fps"
        }
        let resolution = option.width >= 3800 ? "4K" : (option.width >= 1900 ? "1080p" : "\(option.width)×\(option.height)")
        return "\(resolution)  ·  \(camera.frameRate) fps"
    }

    private var lensSelector: some View {
        HStack(spacing: 5) {
            ForEach(camera.lensOptions) { lens in
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    Text(lens.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(camera.selectedLensID == lens.id ? .black : .white)
                        .padding(.horizontal, 13)
                        .frame(height: 31)
                        .background {
                            if camera.selectedLensID == lens.id {
                                Capsule().fill(Color.yellow)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
            }
        }
        .padding(5)
        .background(.black.opacity(0.56), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
    }

    private var adjustmentRail: some View {
        HStack(spacing: 0) {
            ForEach(CameraControlSection.allCases) { section in
                Button {
                    selectedControl = section
                    activeSheet = .controls
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .frame(height: 21)
                        Text(section.title)
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 9)
        .background(.black.opacity(0.54), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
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
                    Text("设置")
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
