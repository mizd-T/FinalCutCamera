import CoreMotion
import SwiftUI
import UIKit

/// Tilt + roll from device motion for the level indicator, like
/// Apple's tilt and roll indicators. Separate observable so ~30 Hz
/// motion updates only invalidate the level view, not the layout.
/// Motion updates run only while the level tool is switched on.
final class LevelModel: ObservableObject {
    /// Roll error in degrees; 0 = horizon level in the current
    /// interface orientation. Positive = device rolled clockwise.
    @Published private(set) var rollDegrees: Double = 0
    /// Pitch in degrees from a vertical screen plane; +90 = screen
    /// facing straight up (overhead shot), -90 = facing down.
    @Published private(set) var pitchDegrees: Double = 0
    /// True when the device is nearly flat, where roll stops being
    /// meaningful and Apple shows crosshairs instead.
    @Published private(set) var isFlat = false
    /// Bubble offset for the flat crosshairs, roughly -1...1.
    @Published private(set) var bubbleOffset = CGSize.zero

    private let motionManager = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var orientationObserver: NSObjectProtocol?
    /// Interface-orientation offset subtracted from device roll,
    /// refreshed on rotation. Main-queue confined.
    private var rollOffsetDegrees: Double = 0
    private var isRunning = false

    init() {
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.qualityOfService = .userInitiated
    }

    deinit {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
        }
    }

    func start() {
        guard !isRunning, motionManager.isDeviceMotionAvailable else { return }
        isRunning = true
        refreshRollOffset()
        if orientationObserver == nil {
            orientationObserver = NotificationCenter.default.addObserver(
                forName: UIDevice.orientationDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshRollOffset()
            }
        }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let gravity = motion.gravity
            // Device roll from portrait-upright, clockwise positive:
            // upright gravity is (0, -1, 0); rotated 90° clockwise it
            // is (1, 0, 0), and atan2(gx, -gy) gives +90 there.
            let deviceRoll = atan2(gravity.x, -gravity.y) * 180 / Double.pi
            let pitch = asin(min(max(-gravity.z, -1), 1)) * 180 / Double.pi
            let flat = abs(gravity.z) > 0.85
            let bubble = CGSize(
                width: min(max(gravity.x, -1), 1),
                height: min(max(-gravity.y, -1), 1)
            )
            DispatchQueue.main.async {
                var roll = deviceRoll - self.rollOffsetDegrees
                // Normalize to -180...180.
                while roll > 180 { roll -= 360 }
                while roll < -180 { roll += 360 }
                self.rollDegrees = roll
                self.pitchDegrees = pitch
                self.isFlat = flat
                self.bubbleOffset = bubble
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        motionManager.stopDeviceMotionUpdates()
    }

    private func refreshRollOffset() {
        let orientation = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.interfaceOrientation ?? .portrait
        switch orientation {
        case .landscapeLeft:
            // Home button on the left: device rolled +90° when level.
            rollOffsetDegrees = 90
        case .landscapeRight:
            rollOffsetDegrees = -90
        case .portraitUpsideDown:
            rollOffsetDegrees = 180
        default:
            rollOffsetDegrees = 0
        }
    }
}

/// Level indicator: counter-rotating horizon line + pitch tick for
/// normal shooting, crosshairs with a bubble for overhead (flat)
/// shots. Turns green when level, like Apple's indicator.
struct LevelIndicatorView: View {
    @ObservedObject var model: LevelModel

    private var isLevel: Bool {
        if model.isFlat {
            return abs(model.bubbleOffset.width) < 0.03
                && abs(model.bubbleOffset.height) < 0.03
        }
        return abs(model.rollDegrees) < 1.5
    }

    private var indicatorColor: Color {
        isLevel ? .green : .yellow
    }

    var body: some View {
        ZStack {
            if model.isFlat {
                crosshairs
            } else {
                horizonLine
                pitchTick
            }
        }
        .frame(width: 150, height: 90)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("水平仪")
        .accessibilityValue(
            model.isFlat
                ? "俯拍模式"
                : String(format: "滚动 %.1f 度，俯仰 %.1f 度", model.rollDegrees, model.pitchDegrees)
        )
    }

    /// Horizon line counter-rotates against device roll so it stays
    /// parallel to the real horizon; the fixed center circle is the
    /// reference it aligns with when level.
    private var horizonLine: some View {
        ZStack {
            HStack(spacing: 14) {
                Rectangle()
                    .fill(indicatorColor.opacity(0.85))
                    .frame(width: 42, height: 1.5)
                Rectangle()
                    .fill(indicatorColor.opacity(0.85))
                    .frame(width: 42, height: 1.5)
            }
            .rotationEffect(.degrees(-model.rollDegrees))

            Circle()
                .stroke(indicatorColor.opacity(0.9), lineWidth: 1.2)
                .frame(width: 9, height: 9)

            if abs(model.rollDegrees) >= 1.5 {
                Text(String(format: "%.1f°", model.rollDegrees))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(indicatorColor)
                    .offset(y: 22)
            }
        }
    }

    /// Pitch tick sliding on a short vertical scale at the right:
    /// centered when the screen plane is vertical.
    private var pitchTick: some View {
        let clampedPitch = min(max(model.pitchDegrees, -45), 45)
        return ZStack {
            Rectangle()
                .fill(.white.opacity(0.35))
                .frame(width: 1, height: 44)
            Rectangle()
                .fill(indicatorColor.opacity(0.9))
                .frame(width: 10, height: 1.5)
                .offset(y: CGFloat(clampedPitch) / 45 * 22)
        }
        .offset(x: 66)
    }

    /// Overhead-shot crosshairs: fixed cross + bubble that centers
    /// when the device is flat and level.
    private var crosshairs: some View {
        ZStack {
            Rectangle()
                .fill(.white.opacity(0.45))
                .frame(width: 72, height: 1)
            Rectangle()
                .fill(.white.opacity(0.45))
                .frame(width: 1, height: 72)
            Circle()
                .stroke(.white.opacity(0.45), lineWidth: 1)
                .frame(width: 34, height: 34)
            Circle()
                .fill(indicatorColor.opacity(0.9))
                .frame(width: 9, height: 9)
                .offset(
                    x: model.bubbleOffset.width * 30,
                    y: model.bubbleOffset.height * 30
                )
        }
    }
}
