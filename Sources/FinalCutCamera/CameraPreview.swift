import AVFoundation
import SwiftUI
import UIKit

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let onFocus: (CGPoint) -> Void
    var onRotationAngleChange: ((CGFloat) -> Void)? = nil

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.configure(with: session)
        view.onFocus = onFocus
        view.onRotationAngleChange = onRotationAngleChange
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.configure(with: session)
        uiView.onFocus = onFocus
        uiView.onRotationAngleChange = onRotationAngleChange
    }
}

final class PreviewView: UIView {
    var onFocus: ((CGPoint) -> Void)?
    var onRotationAngleChange: ((CGFloat) -> Void)?

    private var observedSession: AVCaptureSession?
    private var sessionStartObserver: NSObjectProtocol?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var rotationDeviceID: String?

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        installFocusGesture()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installFocusGesture()
    }

    deinit {
        rotationObservation?.invalidate()
        if let sessionStartObserver {
            NotificationCenter.default.removeObserver(sessionStartObserver)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refreshRotationCoordinator()
        applyCurrentPreviewRotation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshRotationCoordinator()
        applyCurrentPreviewRotation()
    }

    func configure(with session: AVCaptureSession) {
        if previewLayer.session !== session {
            previewLayer.session = session
        }

        if observedSession !== session {
            if let sessionStartObserver {
                NotificationCenter.default.removeObserver(sessionStartObserver)
            }
            observedSession = session
            sessionStartObserver = NotificationCenter.default.addObserver(
                forName: AVCaptureSession.didStartRunningNotification,
                object: session,
                queue: .main
            ) { [weak self] _ in
                self?.refreshRotationCoordinator()
            }
        }

        // The preview can be created before the capture session has attached
        // its video input. The start notification above retries once it is ready.
        refreshRotationCoordinator()
    }

    private func installFocusGesture() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    private func refreshRotationCoordinator() {
        guard #available(iOS 17.0, *), let session = observedSession else { return }

        let videoDevice = session.inputs
            .compactMap { $0 as? AVCaptureDeviceInput }
            .first(where: { $0.ports.contains(where: { $0.mediaType == .video }) })?
            .device

        guard let videoDevice else { return }

        // Keep one coordinator per active camera. This also handles front/rear
        // camera switches without leaving the preview attached to an old device.
        guard rotationDeviceID != videoDevice.uniqueID else { return }

        rotationObservation?.invalidate()
        rotationObservation = nil
        rotationCoordinator = AVCaptureDevice.RotationCoordinator(
            device: videoDevice,
            previewLayer: previewLayer
        )
        rotationDeviceID = videoDevice.uniqueID

        guard let rotationCoordinator else { return }
        rotationObservation = rotationCoordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.initial, .new]
        ) { [weak self] coordinator, _ in
            DispatchQueue.main.async {
                self?.applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
            }
        }
    }

    private func applyCurrentPreviewRotation() {
        guard #available(iOS 17.0, *), let rotationCoordinator else { return }
        applyPreviewRotation(rotationCoordinator.videoRotationAngleForHorizonLevelPreview)
    }

    private func applyPreviewRotation(_ angle: CGFloat) {
        // Report the angle even if the preview connection rejects it, so the
        // monitor data output can still align its buffers with the preview.
        onRotationAngleChange?(angle)
        guard let connection = previewLayer.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let layerPoint = recognizer.location(in: self)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
        onFocus?(devicePoint)
    }
}
