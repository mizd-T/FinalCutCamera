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
        GeometryReader { geometry in
            ZStack {
                Color.black

                if camera.authorizationGranted {
                    CameraPreview(session: camera.session, onFocus: camera.focus(at:))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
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

                    Spacer(minLength: 24)

                    VStack(spacing: 18) {
                        parameterStrip
                        bottomBar
                    }
                }
                .padding(.top, max(geometry.safeAreaInsets.top, 44) + 8)
                .padding(.bottom, max(geometry.safeAreaInsets.bottom, 24) + 10)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background(Color.black)
        }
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

    private var topBar: some View {
        HStack(alignment: .center) {
            Button {
                activeSheet = .controls
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.38), in: Circle())
            }
            .accessibilityLabel("拍摄控制")

            Spacer()

            VStack(spacing: 3) {
                Text(camera.deviceName.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                HStack(spacing: 5) {
                    Circle()
                        .fill(camera.isRunning ? Color.green : Color.gray)
                        .frame(width: 5, height: 5)
                    Text(camera.isRecording ? "REC" : (camera.isRunning ? "READY" : "OFFLINE"))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1)
                }
                .foregroundStyle(camera.isRecording ? .red : .white.opacity(0.75))
            }

            Spacer()

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.38), in: Circle())
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)
            .accessibilityLabel("切换摄像头")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private var parameterStrip: some View {
        HStack(spacing: 0) {
            parameter(title: "ISO", value: String(format: "%.0f", camera.iso))
            divider
            parameter(title: "SHUTTER", value: shutterLabel)
            divider
            parameter(title: "WB", value: String(format: "%.0fK", camera.whiteBalanceKelvin))
            divider
            parameter(title: "ZOOM", value: String(format: "%.1f×", camera.zoomFactor))
        }
        .padding(.vertical, 10)
        .background(.black.opacity(0.46), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 22)
    }

    private func parameter(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.58))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.18))
            .frame(width: 1, height: 25)
    }

    private var shutterLabel: String {
        let seconds = max(camera.shutterSeconds, 0.0001)
        if seconds < 1 {
            return "1/\(Int((1 / seconds).rounded()))"
        }
        return String(format: "%.1fs", seconds)
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            Button {
                camera.refreshRecordings()
                activeSheet = .media
            } label: {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 21, weight: .regular))
                    .frame(width: 52, height: 52)
            }
            .accessibilityLabel("打开媒体库")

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
                    .frame(width: 76, height: 76)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(.red)
                                .frame(width: 27, height: 27)
                        } else {
                            Circle()
                                .fill(.red)
                                .frame(width: 58, height: 58)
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
                Image(systemName: "dial.low")
                    .font(.system(size: 21, weight: .regular))
                    .frame(width: 52, height: 52)
            }
            .accessibilityLabel("专业参数")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
    }
}

#Preview {
    CameraScreen()
}
