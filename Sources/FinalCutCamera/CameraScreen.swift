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
    @State private var isZooming = false
    @State private var zoomAtGestureStart = 1.0

    var body: some View {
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
                Spacer(minLength: 0)
                zoomSelector
                    .padding(.bottom, 18)
                bottomControls
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .safeAreaPadding(.top)
            .safeAreaPadding(.bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .all)
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task { await camera.requestAccessAndStart() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .controls:
                CameraControlsView(camera: camera)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .media:
                MediaLibraryView(camera: camera)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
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

    // The original camera's hierarchy is viewfinder-first: a quiet status row,
    // direct lens/zoom selection, then a compact capture and adjustment rail.
    private var topBar: some View {
        HStack(alignment: .center, spacing: 18) {
            roundButton("square.stack") {
                camera.refreshRecordings()
                activeSheet = .media
            }
            .accessibilityLabel("媒体库")

            Spacer(minLength: 4)

            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(camera.isRecording ? Color.red : Color.white.opacity(0.75))
                        .frame(width: 6, height: 6)
                    Text(camera.isRecording ? "REC" : (camera.isRunning ? "READY" : "CAMERA"))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tracking(1.4)
                        .foregroundStyle(.white)
                    if camera.isRecording {
                        Text("•")
                            .foregroundStyle(.red)
                    }
                }
                Text(camera.deviceName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            roundButton("slider.horizontal.3") {
                activeSheet = .controls
            }
            .accessibilityLabel("相机设置")

            roundButton("arrow.triangle.2.circlepath.camera") {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)
            .accessibilityLabel("切换摄像头")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var zoomSelector: some View {
        HStack(spacing: 0) {
            ForEach(zoomStops, id: \.self) { stop in
                Button {
                    camera.setZoomFactor(stop)
                } label: {
                    Text(zoomLabel(stop))
                        .font(.system(size: 13, weight: abs(camera.zoomFactor - stop) < 0.08 ? .bold : .medium, design: .rounded))
                        .foregroundStyle(abs(camera.zoomFactor - stop) < 0.08 ? .black : .white)
                        .frame(minWidth: 48, minHeight: 38)
                        .background {
                            if abs(camera.zoomFactor - stop) < 0.08 {
                                Circle().fill(.white)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording || !camera.isRunning)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.black.opacity(0.56), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))
    }

    private var zoomStops: [Double] {
        let maximum = camera.maximumZoomFactor
        return [1.0, 2.0, 3.0].filter { $0 <= maximum + 0.01 }
    }

    private func zoomLabel(_ value: Double) -> String {
        value == 1 ? "1×" : String(format: "%.0f×", value)
    }

    private var bottomControls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                adjustmentButton(title: "曝光", value: "ISO \(Int(camera.iso))") {
                    activeSheet = .controls
                }
                adjustmentDivider
                adjustmentButton(title: "白平衡", value: "\(Int(camera.whiteBalanceKelvin)) K") {
                    activeSheet = .controls
                }
                adjustmentDivider
                adjustmentButton(title: "对焦", value: camera.focusMode == .automatic ? "自动" : "手动") {
                    activeSheet = .controls
                }
                adjustmentDivider
                adjustmentButton(title: "格式", value: "\(camera.frameRate) fps") {
                    activeSheet = .controls
                }
            }
            .padding(.vertical, 10)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))

            HStack(alignment: .center) {
                Button {
                    camera.refreshRecordings()
                    activeSheet = .media
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 21, weight: .regular))
                        Text("媒体")
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                }

                Spacer()

                Button {
                    if camera.isRecording {
                        camera.stopRecording()
                    } else {
                        Task { await camera.startRecording() }
                    }
                } label: {
                    Circle()
                        .stroke(.white, lineWidth: 3)
                        .frame(width: 72, height: 72)
                        .overlay {
                            if camera.isRecording {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(.red)
                                    .frame(width: 25, height: 25)
                            } else {
                                Circle()
                                    .fill(.red)
                                    .frame(width: 56, height: 56)
                            }
                        }
                }
                .disabled(!camera.isRunning)
                .opacity(camera.isRunning ? 1 : 0.45)
                .accessibilityLabel(camera.isRecording ? "停止录制" : "开始录制")

                Spacer()

                Button {
                    activeSheet = .controls
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 21, weight: .regular))
                        Text("调整")
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func adjustmentButton(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.64))
                Text(value)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var adjustmentDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.16))
            .frame(width: 1, height: 28)
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.48), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    CameraScreen()
}
