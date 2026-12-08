import AVFoundation
import Combine

@MainActor
final class CameraSession: ObservableObject {
    let session = AVCaptureSession()

    @Published private(set) var authorizationGranted = false
    @Published private(set) var isRunning = false
    @Published private(set) var status = "Camera access is required to start the viewfinder."

    private var configured = false
    private let sessionQueue = DispatchQueue(label: "com.mizdt.FinalCutCamera.session")

    func requestAccessAndStart() async {
        let current = AVCaptureDevice.authorizationStatus(for: .video)
        let granted: Bool

        if current == .authorized {
            granted = true
        } else if current == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            granted = false
        }

        authorizationGranted = granted
        guard granted else {
            status = "Camera access is unavailable. Enable it in iOS Settings."
            return
        }

        configureAndStart()
    }

    private func configureAndStart() {
        guard !configured else {
            startRunning()
            return
        }

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            defer { self.session.commitConfiguration() }

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                let input = try? AVCaptureDeviceInput(device: device),
                self.session.canAddInput(input)
            else {
                Task { @MainActor in self.status = "Unable to configure the selected camera." }
                return
            }

            self.session.addInput(input)
            self.configured = true
            self.session.startRunning()

            Task { @MainActor in
                self.isRunning = self.session.isRunning
                self.status = self.isRunning ? "Camera is ready." : "Camera could not be started."
            }
        }
    }

    private func startRunning() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
            Task { @MainActor in self.isRunning = self.session.isRunning }
        }
    }
}
