import SwiftUI
import AVFoundation

struct CameraScreen: View {
    @StateObject private var camera = CameraSession()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if camera.authorizationGranted {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 36, weight: .light))
                    Text(camera.status)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                    if camera.canRequestAccess {
                        Button("Allow Camera Access") {
                            Task { await camera.requestAccessAndStart() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(28)
            }

            VStack(spacing: 0) {
                HStack {
                    Text("FINALCUT CAMERA")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(1.6)
                    Spacer()
                    Circle()
                        .fill(camera.isRunning ? Color.green : Color.gray)
                        .frame(width: 7, height: 7)
                    Text(camera.isRunning ? "READY" : "OFFLINE")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Spacer()

                HStack {
                    Button {} label: {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 20, weight: .regular))
                    }
                    Spacer()
                    Button {} label: {
                        Circle()
                            .stroke(.white, lineWidth: 3)
                            .frame(width: 68, height: 68)
                            .overlay(Circle().fill(.red).frame(width: 54, height: 54))
                    }
                    .accessibilityLabel("Record video")
                    Spacer()
                    Button {} label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 20, weight: .regular))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 42)
                .padding(.bottom, 28)
            }
        }
        .task { await camera.requestAccessAndStart() }
    }
}

private extension CameraSession {
    var canRequestAccess: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
    }
}

#Preview {
    CameraScreen()
}
