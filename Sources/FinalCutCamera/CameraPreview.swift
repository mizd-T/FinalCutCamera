import AVFoundation
import SwiftUI
import UIKit

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// (devicePoint, layerPoint) for a single tap: focus + meter.
    let onTap: (CGPoint, CGPoint) -> Void
    /// (devicePoint, layerPoint) for touch-and-hold: AE/AF lock.
    let onLongPress: (CGPoint, CGPoint) -> Void
    /// Two-finger tap: hide/show monitor overlays (Apple 2.4).
    var onTwoFingerTap: (() -> Void)? = nil
    var onRotationAngleChange: ((CGFloat) -> Void)? = nil

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.configure(with: session)
        view.onTap = onTap
        view.onLongPress = onLongPress
        view.onTwoFingerTap = onTwoFingerTap
        view.onRotationAngleChange = onRotationAngleChange
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.configure(with: session)
        uiView.onTap = onTap
        uiView.onLongPress = onLongPress
        uiView.onTwoFingerTap = onTwoFingerTap
        uiView.onRotationAngleChange = onRotationAngleChange
    }
}

final class PreviewView: UIView {
    var onTap: ((CGPoint, CGPoint) -> Void)?
    var onLongPress: ((CGPoint, CGPoint) -> Void)?
    var onTwoFingerTap: (() -> Void)?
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
        let longPress = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.45
        // A touch-and-hold must not also fire the tap (which would
        // immediately unlock what the long press just locked).
        tap.require(toFail: longPress)
        let twoFingerTap = UITapGestureRecognizer(
            target: self,
            action: #selector(handleTwoFingerTap(_:))
        )
        twoFingerTap.numberOfTouchesRequired = 2
        // A two-finger tap must not also register as a focus tap.
        tap.require(toFail: twoFingerTap)
        addGestureRecognizer(tap)
        addGestureRecognizer(longPress)
        addGestureRecognizer(twoFingerTap)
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
        onTap?(devicePoint, layerPoint)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        let layerPoint = recognizer.location(in: self)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
        onLongPress?(devicePoint, layerPoint)
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        onTwoFingerTap?()
    }
}


/// Vertical continuous-zoom slider with focal-length readout, shared
/// by portrait (right edge of the preview card) and landscape (inside
/// the viewfinder). Log-scale mapping so the low end gets fine control.
struct ZoomSliderView: View {
    @ObservedObject var camera: CameraSession
    var height: CGFloat = 220

    var body: some View {
        VStack(spacing: 8) {
            Text(camera.focalLengthText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.yellow)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 52)

            Image(systemName: "plus.magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))

            GeometryReader { geometry in
                let trackHeight = geometry.size.height
                let fraction = zoomFraction
                ZStack {
                    Capsule()
                        .fill(.white.opacity(0.22))
                        .frame(width: 4, height: trackHeight)
                    Capsule()
                        .fill(.yellow)
                        .frame(width: 4, height: max(4, trackHeight * fraction))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    Circle()
                        .fill(.white)
                        .frame(width: 22, height: 22)
                        .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
                        .offset(y: (0.5 - fraction) * max(0, trackHeight - 22))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let normalized = 1 - min(
                                max(gesture.location.y / max(trackHeight, 1), 0),
                                1
                            )
                            camera.setZoomFactor(zoom(forFraction: normalized))
                        }
                )
            }
            .frame(width: 44, height: height)

            Image(systemName: "minus.magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background(.black.opacity(0.45), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("连续变焦")
        .accessibilityValue(camera.focalLengthText)
    }

    private var zoomFraction: CGFloat {
        let maxZoom = max(camera.maximumZoomFactor, 1.01)
        let fraction = log(max(camera.zoomFactor, 1)) / log(maxZoom)
        return CGFloat(min(max(fraction, 0), 1))
    }

    private func zoom(forFraction fraction: CGFloat) -> Double {
        let maxZoom = max(camera.maximumZoomFactor, 1.01)
        return exp(Double(min(max(fraction, 0), 1)) * log(maxZoom))
    }
}
