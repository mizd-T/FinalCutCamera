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
                        .padding(.top, max(geometry.safeAreaInsets.top, 8) + 8)

                    Spacer(minLength: 12)

                    VStack(spacing: 0) {
                        zoomSelector
                            .padding(.bottom, 32)

                        parameterStrip
                            .padding(.bottom, 22)

                        bottomBar
                            .padding(.bottom, max(geometry.safeAreaInsets.bottom, 8) + 8)
                    }
                }
                .padding(.horizontal, 30)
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
        HStack(alignment: .center, spacing: 0) {
            roundButton("square.stack.3d.up") {
                camera.refreshRecordings()
                activeSheet = .media
            }
            .accessibilityLabel("媒体")

            Spacer(minLength: 12)

            VStack(spacing: 7) {
                Circle()
                    .fill(camera.isRunning ? Color.green : Color.gray)
                    .frame(width: 11, height: 11)
                Text(camera.cameraPosition == .back ? "后置摄像头" : "前置摄像头")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(minWidth: 130)

            Spacer(minLength: 12)

            roundButton("slider.horizontal.3") {
                activeSheet = .controls
            }
            .accessibilityLabel("设置")

            Spacer().frame(width: 14)

            roundButton("camera.rotate") {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)
            .accessibilityLabel("切换摄像头")
        }
        .foregroundStyle(.white)
    }

    private var zoomSelector: some View {
        HStack(spacing: 0) {
            ForEach([1.0, 2.0, 3.0], id: \.self) { stop in
                Button {
                    camera.setZoomFactor(stop)
                } label: {
                    Text("\(Int(stop))×")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelectedZoom(stop) ? .black : .white)
                        .frame(width: 72, height: 72)
                        .background {
                            if isSelectedZoom(stop) {
                                Circle().fill(.white)
                            }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording || !camera.isRunning || stop > camera.maximumZoomFactor)
                .opacity(stop > camera.maximumZoomFactor ? 0.35 : 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.black.opacity(0.35), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1.5))
        .fixedSize()
    }

    private func isSelectedZoom(_ stop: Double) -> Bool {
        abs(camera.zoomFactor - stop) < 0.12
    }

    private var parameterStrip: some View {
        HStack(spacing: 0) {
            parameter(title: "曝光", value: "ISO  \(Int(camera.iso.rounded()))")
            parameterDivider
            parameter(title: "白平衡", value: String(format: "%.0f K", camera.whiteBalanceKelvin))
            parameterDivider
            parameter(title: "对焦", value: camera.focusMode == .automatic ? "自动" : "手动")
            parameterDivider
            parameter(title: "格式", value: "\(camera.frameRate) fps")
        }
        .padding(.vertical, 20)
        .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(.white.opacity(0.20), lineWidth: 1.5))
    }

    private func parameter(title: String, value: String) -> some View {
        Button {
            activeSheet = .controls
        } label: {
            VStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var parameterDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(width: 1, height: 54)
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            Button {
                camera.refreshRecordings()
                activeSheet = .media
            } label: {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 37, weight: .semibold))
                        .frame(height: 42)
                    Text("媒体")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 78)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                if camera.isRecording {
                    camera.stopRecording()
                } else {
                    Task { await camera.startRecording() }
                }
            } label: {
                Circle()
                    .stroke(.white, lineWidth: 5)
                    .frame(width: 142, height: 142)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(.red)
                                .frame(width: 48, height: 48)
                        } else {
                            Circle()
                                .fill(.red)
                                .frame(width: 112, height: 112)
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
                VStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 37, weight: .semibold))
                        .frame(height: 42)
                    Text("调整")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 78)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 29, weight: .medium))
                .frame(width: 78, height: 78)
                .background(.black.opacity(0.22), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    CameraScreen()
}
