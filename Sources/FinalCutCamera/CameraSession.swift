import AVFoundation
import Combine
import Photos
import Foundation
import UIKit

enum CameraExposureMode: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
    var title: String { self == .automatic ? "自动" : "手动" }
}

enum CameraWhiteBalanceMode: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
    var title: String { self == .automatic ? "自动" : "手动" }
}

enum CameraFocusMode: String, CaseIterable, Identifiable {
    case automatic
    case manual

    var id: String { rawValue }
    var title: String { self == .automatic ? "自动" : "手动" }
}

enum CameraCodec: String, CaseIterable, Identifiable {
    case hevc
    case h264
    case proRes

    var id: String { rawValue }
    var title: String {
        switch self {
        case .hevc: return "HEVC"
        case .h264: return "H.264"
        case .proRes: return "ProRes"
        }
    }
    var avCodecType: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .h264: return .h264
        case .proRes: return .proRes422HQ
        }
    }
    /// Rough bitrate relative to HEVC, for remaining-time estimates.
    var bitrateMultiplier: Double {
        switch self {
        case .hevc: return 1
        case .h264: return 1.6
        case .proRes: return 12
        }
    }
}

enum CameraColorSpace: String, CaseIterable, Identifiable {
    case sdr
    case hdr
    case log

    var id: String { rawValue }
    var title: String {
        switch self {
        case .sdr: return "SDR"
        case .hdr: return "HDR"
        case .log: return "Log"
        }
    }
}

enum CameraStabilization: String, CaseIterable, Identifiable {
    case off
    case standard
    case cinematic
    case cinematicExtended

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "关闭"
        case .standard: return "标准"
        case .cinematic: return "电影"
        case .cinematicExtended: return "电影增强"
        }
    }
    var avMode: AVCaptureVideoStabilizationMode {
        switch self {
        case .off: return .off
        case .standard: return .standard
        case .cinematic: return .cinematic
        case .cinematicExtended: return .cinematicExtended
        }
    }
    /// Cinematic modes crop the edges of the frame to stabilize.
    var cropsFrame: Bool { self == .cinematic || self == .cinematicExtended }
}

/// Interface orientation lock, like Apple's orientation setting.
enum CameraOrientationLock: String, CaseIterable, Identifiable {
    case automatic
    case portrait
    case landscapeLeft
    case landscapeRight

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "自动"
        case .portrait: return "竖屏"
        case .landscapeLeft: return "横屏左"
        case .landscapeRight: return "横屏右"
        }
    }
    var interfaceOrientationMask: UIInterfaceOrientationMask {
        switch self {
        case .automatic: return .allButUpsideDown
        case .portrait: return .portrait
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        }
    }
}

/// Recording capsule display: elapsed duration or time-of-day
/// timecode, like Apple's timecode options.
enum CameraTimecodeMode: String, CaseIterable, Identifiable {
    case elapsed
    case timeOfDay

    var id: String { rawValue }
    var title: String {
        switch self {
        case .elapsed: return "录制时长"
        case .timeOfDay: return "时间码"
        }
    }
}

/// One selectable audio input (built-in mic, wired headset, USB mic…).
struct AudioInputOption: Identifiable, Hashable {
    let id: String // AVAudioSessionPortDescription.uid
    let name: String
}

/// Fixed white-balance presets, as in Apple's manual controls.
struct WhiteBalancePreset: Identifiable {
    let title: String
    let kelvin: Double
    let symbol: String
    var id: String { title }

    static let all: [WhiteBalancePreset] = [
        WhiteBalancePreset(title: "日光", kelvin: 5600, symbol: "sun.max"),
        WhiteBalancePreset(title: "阴天", kelvin: 6500, symbol: "cloud.sun"),
        WhiteBalancePreset(title: "阴影", kelvin: 7500, symbol: "sun.haze"),
        WhiteBalancePreset(title: "钨丝灯", kelvin: 3200, symbol: "lightbulb"),
        WhiteBalancePreset(title: "荧光灯", kelvin: 4000, symbol: "light.beacon.max")
    ]
}

struct CameraLensOption: Identifiable, Hashable {
    let id: String
    let title: String
}

struct CameraFormatOption: Identifiable, Hashable {
    let id: Int
    let width: Int
    let height: Int
    let maximumFrameRate: Int
    let supportsHDR: Bool

    var title: String {
        let resolution = width >= 3800 ? "4K" : (width >= 1900 ? "1080p" : "\(width)×\(height)")
        let hdr = supportsHDR ? " · HDR" : ""
        return "\(resolution) · 最高 \(maximumFrameRate) fps\(hdr)"
    }
}

final class CameraSession: NSObject, ObservableObject {
    let session = AVCaptureSession()

    @Published private(set) var authorizationGranted = false
    @Published private(set) var isRunning = false
    @Published private(set) var isRecording = false
    @Published private(set) var audioLevels: [Double] = [0, 0]
    @Published private(set) var audioPeaks: [Double] = [0, 0]
    @Published private(set) var status = "正在准备相机…"
    @Published private(set) var cameraPosition: AVCaptureDevice.Position = .back
    @Published private(set) var deviceName = "后置摄像头"
    @Published private(set) var lastRecordingURL: URL?
    @Published private(set) var recordedVideos: [URL] = []
    @Published private(set) var lastRecordingThumbnail: UIImage?
    @Published private(set) var recordingStartedAt: Date?

    @Published private(set) var exposureMode: CameraExposureMode = .automatic
    @Published private(set) var whiteBalanceMode: CameraWhiteBalanceMode = .automatic
    @Published private(set) var focusMode: CameraFocusMode = .automatic

    @Published private(set) var iso: Double = 100
    @Published private(set) var minimumISO: Double = 25
    @Published private(set) var maximumISO: Double = 800
    @Published private(set) var exposureTargetBias: Double = 0
    @Published private(set) var minimumExposureTargetBias: Double = -2
    @Published private(set) var maximumExposureTargetBias: Double = 2
    @Published private(set) var shutterSeconds: Double = 1.0 / 60.0
    @Published private(set) var minimumShutterSeconds: Double = 1.0 / 8000.0
    @Published private(set) var maximumShutterSeconds: Double = 1.0 / 4.0
    @Published private(set) var whiteBalanceKelvin: Double = 5000
    @Published private(set) var whiteBalanceTint: Double = 0
    @Published private(set) var focusPosition: Double = 0.5
    @Published private(set) var zoomFactor: Double = 1
    @Published private(set) var maximumZoomFactor: Double = 6
    @Published private(set) var supportedFrameRates: [Int] = [30]
    @Published private(set) var frameRate: Int = 30
    @Published private(set) var formatOptions: [CameraFormatOption] = []
    @Published private(set) var selectedFormatID: Int = 0
    @Published private(set) var lensOptions: [CameraLensOption] = []
    @Published private(set) var selectedLensID = "wide"
    @Published private(set) var codec: CameraCodec = .hevc
    @Published private(set) var colorSpace: CameraColorSpace = .sdr
    @Published private(set) var stabilization: CameraStabilization = .standard
    /// Options the current device / format / output actually support.
    /// ProRes and Log simply never appear on hardware without them.
    @Published private(set) var availableCodecs: [CameraCodec] = [.hevc, .h264]
    @Published private(set) var availableColorSpaces: [CameraColorSpace] = [.sdr]
    @Published private(set) var availableStabilizationModes: [CameraStabilization] = [.off, .standard]
    @Published private(set) var monitorTools: MonitorTools = []
    /// AE/AF locked via touch-and-hold on the preview.
    @Published private(set) var aeAfLocked = false
    @Published private(set) var orientationLock: CameraOrientationLock = .automatic
    /// Mirror front-camera recordings to match the preview.
    @Published private(set) var mirrorFrontCamera = true
    @Published private(set) var audioInputs: [AudioInputOption] = []
    /// nil = automatic routing (system picks the input).
    @Published private(set) var selectedAudioInputUID: String?
    @Published private(set) var currentAudioInputName = "内置麦克风"
    /// Pure-SwiftUI guide overlays, shared by portrait and landscape so
    /// they survive rotation like the frame-processed monitor tools.
    @Published var gridEnabled = false
    @Published var levelEnabled = false {
        didSet {
            if levelEnabled {
                levelModel.start()
            } else {
                levelModel.stop()
            }
        }
    }
    /// Crop / aspect guides also live on the session (they used to be
    /// per-layout @State, so portrait and landscape disagreed and the
    /// settings Tools page could not bind to them).
    @Published var cropEnabled = false
    @Published var aspectGuidesEnabled = false
    @Published var selectedAspectRatio = "关闭"
    /// Two-finger tap on the preview hides/shows every monitor overlay
    /// without losing the individual tool toggle states (Apple 2.4).
    @Published private(set) var overlaysVisible = true
    /// Focus-peaking sensitivity 0...1 (higher = more edges shown).
    @Published private(set) var peakingSensitivity: Double = 0.65
    /// Focus-peaking outline color.
    @Published private(set) var peakingColor: CameraPeakingColor = .green
    /// Zebra / overexposure threshold as luma 0.70...1.00.
    @Published private(set) var zebraThreshold: Double = 0.95
    /// Stereo audio meter on the portrait main UI. Default off to
    /// match Apple's portrait layout; landscape always shows its rail
    /// meter. Enabling it also runs mic metering before recording.
    @Published private(set) var portraitAudioMeterEnabled = false
    @Published private(set) var timecodeMode: CameraTimecodeMode = .elapsed

    /// Tilt/roll for the level indicator. Separate observable so
    /// ~30 Hz motion updates only invalidate the level view.
    let levelModel = LevelModel()

    /// Latest monitor overlay / histogram. Separate observable so frame-rate
    /// updates do not invalidate the whole camera layout.
    let monitorModel = MonitorOverlayModel()

    private let sessionQueue = DispatchQueue(label: "com.mizdt.FinalCutCamera.session", qos: .userInitiated)
    private let videoDataQueue = DispatchQueue(label: "com.mizdt.FinalCutCamera.monitor", qos: .userInitiated)
    private let movieOutput = AVCaptureMovieFileOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private lazy var monitorProcessor = MonitorFrameProcessor(model: monitorModel)
    private var monitorOutputAdded = false
    private var monitorRotationAngle: CGFloat = 90
    /// Session-queue confined mirror of `!monitorTools.isEmpty`.
    private var monitorEnabled = false
    private var audioMeterTimer: DispatchSourceTimer?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var activeDevice: AVCaptureDevice?
    private var activePosition: AVCaptureDevice.Position = .back
    private var rearLensDevices: [String: AVCaptureDevice] = [:]
    private var isConfigured = false
    private var exposureIsManual = false
    private var whiteBalanceIsManual = false
    private var focusIsManual = false
    /// Session-queue confined mirror of `aeAfLocked`.
    private var aeAfLockActive = false
    private var notificationObservers: [NSObjectProtocol] = []
    private var thumbnailSourceURL: URL?
    /// Session-queue confined mirrors of the published recording settings.
    private var currentCodec: CameraCodec = .hevc
    private var currentColorSpace: CameraColorSpace = .sdr
    private var currentStabilization: CameraStabilization = .standard
    /// False until the user has a saved color-space preference. While
    /// false, applyRecordingSettings defaults to HDR when the format
    /// supports it (Apple's default), without persisting SDR first.
    private var colorSpacePreferenceRestored = false
    /// User-chosen resolution / frame rate, persisted like Apple's
    /// retained format settings. Session-queue confined after init.
    /// Automatic fallbacks (lens/camera without the format) never
    /// overwrite these, so switching back restores the choice.
    private var savedFormatWidth: Int?
    private var savedFormatHeight: Int?
    private var savedFrameRate: Int?
    /// Session-queue confined mirror of `portraitAudioMeterEnabled`.
    private var portraitMeterEnabled = false

    private enum DefaultsKey {
        static let codec = "recording.codec"
        static let colorSpace = "recording.colorSpace"
        static let stabilization = "recording.stabilization"
        static let orientationLock = "settings.orientationLock"
        static let mirrorFrontCamera = "settings.mirrorFrontCamera"
        static let audioInputUID = "settings.audioInputUID"
        static let peakingSensitivity = "monitor.peakingSensitivity"
        static let peakingColor = "monitor.peakingColor"
        static let zebraThreshold = "monitor.zebraThreshold"
        static let timecodeMode = "settings.timecodeMode"
        static let formatWidth = "recording.formatWidth"
        static let formatHeight = "recording.formatHeight"
        static let frameRate = "recording.frameRate"
        static let portraitAudioMeter = "settings.portraitAudioMeter"
    }

    private lazy var recordingDelegate = MovieRecordingDelegate { [weak self] url, error in
        self?.finishRecording(at: url, error: error)
    }

    var recordingsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    override init() {
        // Restore persisted recording settings; applyRecordingSettings
        // validates them against the real device once configured.
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: DefaultsKey.codec),
           let restored = CameraCodec(rawValue: raw) {
            currentCodec = restored
            codec = restored
        }
        if let raw = defaults.string(forKey: DefaultsKey.colorSpace),
           let restored = CameraColorSpace(rawValue: raw) {
            currentColorSpace = restored
            colorSpace = restored
            colorSpacePreferenceRestored = true
        }
        if let raw = defaults.string(forKey: DefaultsKey.stabilization),
           let restored = CameraStabilization(rawValue: raw) {
            currentStabilization = restored
            stabilization = restored
        }
        if let raw = defaults.string(forKey: DefaultsKey.orientationLock),
           let restored = CameraOrientationLock(rawValue: raw) {
            orientationLock = restored
        }
        if defaults.object(forKey: DefaultsKey.mirrorFrontCamera) != nil {
            mirrorFrontCamera = defaults.bool(forKey: DefaultsKey.mirrorFrontCamera)
        }
        selectedAudioInputUID = defaults.string(forKey: DefaultsKey.audioInputUID)
        if defaults.object(forKey: DefaultsKey.peakingSensitivity) != nil {
            peakingSensitivity = min(max(defaults.double(forKey: DefaultsKey.peakingSensitivity), 0), 1)
        }
        if defaults.object(forKey: DefaultsKey.zebraThreshold) != nil {
            zebraThreshold = min(max(defaults.double(forKey: DefaultsKey.zebraThreshold), 0.70), 1)
        }
        if let raw = defaults.string(forKey: DefaultsKey.timecodeMode),
           let restored = CameraTimecodeMode(rawValue: raw) {
            timecodeMode = restored
        }
        if let raw = defaults.string(forKey: DefaultsKey.peakingColor),
           let restored = CameraPeakingColor(rawValue: raw) {
            peakingColor = restored
        }
        if defaults.object(forKey: DefaultsKey.formatWidth) != nil,
           defaults.object(forKey: DefaultsKey.formatHeight) != nil {
            savedFormatWidth = defaults.integer(forKey: DefaultsKey.formatWidth)
            savedFormatHeight = defaults.integer(forKey: DefaultsKey.formatHeight)
        }
        if defaults.object(forKey: DefaultsKey.frameRate) != nil {
            savedFrameRate = defaults.integer(forKey: DefaultsKey.frameRate)
        }
        if defaults.object(forKey: DefaultsKey.portraitAudioMeter) != nil {
            // Local first: reading a stored property before
            // super.init() is a compile error in a subclass.
            let meterEnabled = defaults.bool(forKey: DefaultsKey.portraitAudioMeter)
            portraitAudioMeterEnabled = meterEnabled
            portraitMeterEnabled = meterEnabled
        }
        super.init()
        let center = NotificationCenter.default
        notificationObservers.append(
            center.addObserver(
                forName: AVCaptureSession.wasInterruptedNotification,
                object: session,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.isRunning = false
                self.status = "相机暂时被系统中断，正在等待恢复…"
            }
        )
        notificationObservers.append(
            center.addObserver(
                forName: AVCaptureSession.interruptionEndedNotification,
                object: session,
                queue: .main
            ) { [weak self] _ in
                self?.restartSessionIfNeeded()
            }
        )
        // A runtime error (e.g. media services reset) stops the session
        // without an interruption-ended notification; without this
        // observer the preview stayed dead with buttons dimmed until
        // the app was relaunched.
        notificationObservers.append(
            center.addObserver(
                forName: AVCaptureSession.runtimeErrorNotification,
                object: session,
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
                self.isRunning = false
                self.status = error?.code == .mediaServicesWereReset
                    ? "相机服务已重置，正在恢复…"
                    : "相机出错，正在尝试恢复…"
                self.restartSessionIfNeeded()
            }
        )
        // If an interruption ended (or startRunning failed) while the
        // app was in the background, retry once back in the foreground.
        notificationObservers.append(
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.restartSessionIfNeeded()
            }
        )
        // Audio route changes (headset plugged in/out) refresh the
        // input list shown in settings.
        notificationObservers.append(
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshAudioInputs()
            }
        )
        // Create the monitor processor now, on one thread, rather than
        // lazily from whichever queue touches it first.
        _ = monitorProcessor
        monitorProcessor.setPeakingSensitivity(peakingSensitivity)
        monitorProcessor.setZebraThreshold(zebraThreshold)
        monitorProcessor.setPeakingColor(peakingColor)
    }

    deinit {
        notificationObservers.forEach(NotificationCenter.default.removeObserver)
    }

    func requestAccessAndStart() async {
        let currentStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let granted: Bool

        switch currentStatus {
        case .authorized:
            granted = true
        case .notDetermined:
            granted = await AVCaptureDevice.requestAccess(for: .video)
        default:
            granted = false
        }

        await MainActor.run {
            self.authorizationGranted = granted
            self.status = granted ? "正在启动取景器…" : "相机权限未开启，请在系统设置中允许访问相机。"
        }

        guard granted else { return }
        configureAndStart()
    }

    /// Restarts the capture session after an interruption, runtime
    /// error, or return to foreground, and re-syncs `isRunning` so
    /// the record/flip buttons re-enable. No-op when the session is
    /// unconfigured or already running.
    private func restartSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.session.isRunning else { return }
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isRunning = self.session.isRunning
                self.status = self.isRunning ? "相机已恢复。" : "相机恢复失败，请重新打开取景器。"
            }
        }
    }

    func refreshRecordings() {
        let directory = recordingsDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ))?.filter { $0.pathExtension.lowercased() == "mov" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent } ?? []
        DispatchQueue.main.async {
            self.recordedVideos = files
            self.loadThumbnailIfNeeded(for: files.first)
        }
    }

    /// Generates the bottom-bar thumbnail for the most recent recording.
    /// Main-queue only; generation itself is async and never blocks capture.
    private func loadThumbnailIfNeeded(for url: URL?) {
        guard url != thumbnailSourceURL else { return }
        thumbnailSourceURL = url
        guard let url else {
            lastRecordingThumbnail = nil
            return
        }
        Task { [weak self] in
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 216, height: 216)
            let image = try? await generator.image(at: .zero).image
            await MainActor.run {
                guard let self, self.thumbnailSourceURL == url else { return }
                self.lastRecordingThumbnail = image.map { UIImage(cgImage: $0) }
            }
        }
    }

    func deleteRecording(at url: URL) {
        let directoryPath = recordingsDirectory.standardizedFileURL.path + "/"
        let filePath = url.standardizedFileURL.path
        guard filePath.hasPrefix(directoryPath) else {
            publishStatus("只能删除应用自己保存的录制文件。")
            return
        }
        do {
            try FileManager.default.removeItem(at: url)
            refreshRecordings()
            publishStatus("视频已删除。")
        } catch {
            publishStatus("删除视频失败：\(error.localizedDescription)")
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.movieOutput.isRecording else { return }

            let nextPosition: AVCaptureDevice.Position = self.activePosition == .back ? .front : .back
            let device: AVCaptureDevice?
            if nextPosition == .front {
                device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            } else {
                device = self.rearLensDevices["wide"]
                    ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            }
            guard let device, let newInput = try? AVCaptureDeviceInput(device: device) else {
                self.publishStatus("当前设备没有可用的摄像头。")
                return
            }
            let preference = self.currentFormatPreference()

            self.session.beginConfiguration()
            let oldInput = self.videoInput
            if let oldInput { self.session.removeInput(oldInput) }

            guard self.session.canAddInput(newInput) else {
                if let oldInput, self.session.canAddInput(oldInput) { self.session.addInput(oldInput) }
                self.session.commitConfiguration()
                self.publishStatus("切换摄像头失败，已保留原摄像头。")
                return
            }

            self.session.addInput(newInput)
            self.videoInput = newInput
            self.activeDevice = device
            self.activePosition = nextPosition
            self.applyPreferredFormat(to: device, matching: preference)
            self.exposureIsManual = false
            self.whiteBalanceIsManual = false
            self.focusIsManual = false
            self.aeAfLockActive = false
            self.session.commitConfiguration()
            self.updateMonitorConnection()
            self.applyRecordingSettings()
            if nextPosition == .back {
                self.refreshRearLensOptions(activeDevice: device)
            } else {
                DispatchQueue.main.async {
                    self.lensOptions = []
                    self.selectedLensID = ""
                }
            }
            self.publishDeviceSnapshot(device)
            DispatchQueue.main.async {
                self.cameraPosition = nextPosition
                self.deviceName = nextPosition == .back ? "后置摄像头" : "前置摄像头"
                self.exposureMode = .automatic
                self.whiteBalanceMode = .automatic
                self.focusMode = .automatic
                self.aeAfLocked = false
                self.status = "摄像头已切换。"
            }
        }
    }

    func switchRearLens(_ lensID: String) {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, self.activePosition == .back,
                  !self.movieOutput.isRecording,
                  let device = self.rearLensDevices[lensID],
                  lensID != self.selectedLensID,
                  let newInput = try? AVCaptureDeviceInput(device: device) else { return }
            let preference = self.currentFormatPreference()

            self.session.beginConfiguration()
            let oldInput = self.videoInput
            if let oldInput { self.session.removeInput(oldInput) }

            guard self.session.canAddInput(newInput) else {
                if let oldInput, self.session.canAddInput(oldInput) { self.session.addInput(oldInput) }
                self.session.commitConfiguration()
                self.publishStatus("切换镜头失败，已保留当前镜头。")
                return
            }

            self.session.addInput(newInput)
            self.videoInput = newInput
            self.activeDevice = device
            self.applyPreferredFormat(to: device, matching: preference)
            self.exposureIsManual = false
            self.whiteBalanceIsManual = false
            self.focusIsManual = false
            self.aeAfLockActive = false
            self.session.commitConfiguration()
            self.updateMonitorConnection()
            self.applyRecordingSettings()
            self.publishDeviceSnapshot(device)
            DispatchQueue.main.async {
                self.selectedLensID = lensID
                self.exposureMode = .automatic
                self.whiteBalanceMode = .automatic
                self.focusMode = .automatic
                self.aeAfLocked = false
                self.status = "已切换到\(self.lensOptions.first(where: { $0.id == lensID })?.title ?? "后置镜头")。"
            }
        }
    }

    private func refreshRearLensOptions(activeDevice: AVCaptureDevice) {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: .back
        )
        let orderedTypes: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera
        ]
        let devices = discovery.devices.sorted {
            (orderedTypes.firstIndex(of: $0.deviceType) ?? orderedTypes.count) <
            (orderedTypes.firstIndex(of: $1.deviceType) ?? orderedTypes.count)
        }
        var mapped: [String: AVCaptureDevice] = [:]
        let options = devices.compactMap { device -> CameraLensOption? in
            let id: String
            let title: String
            switch device.deviceType {
            case .builtInUltraWideCamera:
                id = "ultraWide"
                title = "13 mm"
            case .builtInWideAngleCamera:
                id = "wide"
                title = "26 mm"
            case .builtInTelephotoCamera:
                id = "telephoto"
                title = "52 mm"
            default:
                return nil
            }
            mapped[id] = device
            return CameraLensOption(id: id, title: title)
        }
        rearLensDevices = mapped
        let activeID = lensIdentifier(for: activeDevice) ?? "wide"
        DispatchQueue.main.async {
            self.lensOptions = options
            self.selectedLensID = activeID
        }
    }

    private func lensIdentifier(for device: AVCaptureDevice) -> String? {
        switch device.deviceType {
        case .builtInUltraWideCamera: return "ultraWide"
        case .builtInWideAngleCamera: return "wide"
        case .builtInTelephotoCamera: return "telephoto"
        default: return nil
        }
    }

    func focus(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                    if !self.focusIsManual {
                        if device.isFocusModeSupported(.autoFocus) {
                            device.focusMode = .autoFocus
                        } else if device.isFocusModeSupported(.continuousAutoFocus) {
                            device.focusMode = .continuousAutoFocus
                        }
                    }
                }

                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    if !self.exposureIsManual && device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
                self.publishStatus("已设置对焦与测光位置。")
            } catch {
                self.publishStatus("无法调整对焦：\(error.localizedDescription)")
            }
        }
    }

    /// Single tap on the preview: focus + meter at the point, or unlock
    /// AE/AF if it was locked by a previous touch-and-hold.
    func handlePreviewTap(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.aeAfLockActive {
                self.unlockAEAFOnQueue()
            } else {
                // focus(at:) re-dispatches onto the same serial queue.
                self.focus(at: point)
            }
        }
    }

    /// Touch-and-hold on the preview: lock focus and exposure at the
    /// point, like Apple's AE/AF lock. Only in auto modes; in manual
    /// focus/exposure the values are already fixed by the user.
    func lockAEAF(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            guard !self.exposureIsManual && !self.focusIsManual else {
                self.publishStatus("手动曝光/对焦时无需锁定 AE/AF。")
                return
            }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                }
                // .autoFocus focuses once at the point, then holds.
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {
                self.publishStatus("锁定 AE/AF 失败：\(error.localizedDescription)")
                return
            }
            self.aeAfLockActive = true
            DispatchQueue.main.async { self.aeAfLocked = true }
            self.publishStatus("AE/AF 已锁定，轻点画面解锁。")
            // Let auto exposure settle on the new metering point, then
            // freeze it. If the user unlocked meanwhile, do nothing.
            self.sessionQueue.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.aeAfLockActive,
                      let device = self.activeDevice,
                      device.isExposureModeSupported(.locked) else { return }
                do {
                    try device.lockForConfiguration()
                    device.exposureMode = .locked
                    device.unlockForConfiguration()
                } catch {
                    self.publishStatus("锁定曝光失败：\(error.localizedDescription)")
                }
            }
        }
    }

    /// Session-queue only. Returns focus/exposure to continuous auto.
    private func unlockAEAFOnQueue() {
        aeAfLockActive = false
        DispatchQueue.main.async { self.aeAfLocked = false }
        guard let device = activeDevice else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if !focusIsManual && device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if !exposureIsManual && device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            publishStatus("AE/AF 已解锁。")
        } catch {
            publishStatus("解锁 AE/AF 失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Double-tap resets (Apple 1.1 behavior)

    func resetExposure() {
        setExposureMode(.automatic)
        setExposureTargetBias(0)
        publishStatus("曝光已重置为自动。")
    }

    func resetWhiteBalance() {
        setWhiteBalanceMode(.automatic)
        publishStatus("白平衡已重置为自动。")
    }

    func resetFocus() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.aeAfLockActive {
                self.unlockAEAFOnQueue()
            }
        }
        setFocusMode(.automatic)
        publishStatus("对焦已重置为自动。")
    }

    /// Applies a fixed white-balance preset (tint 0), switching to
    /// manual white balance. Serial session queue keeps the two steps
    /// in order.
    func applyWhiteBalancePreset(_ preset: WhiteBalancePreset) {
        setWhiteBalanceMode(.manual)
        setWhiteBalance(temperature: preset.kelvin, tint: 0)
        publishStatus("白平衡预置：\(preset.title) \(Int(preset.kelvin))K。")
    }

    /// 180° shutter: exposure duration = 1 / (2 × frame rate).
    func setShutterAngle180() {
        let fps = max(frameRate, 1)
        setShutterDuration(1.0 / (2.0 * Double(fps)))
        publishStatus("快门已设为 180°（1/\(2 * fps)）。")
    }

    /// Equivalent focal length readout for the zoom slider, e.g.
    /// "26 MM" on the wide lens, "1.5×" on the front camera.
    /// Read from the main thread (published state).
    var focalLengthText: String {
        let base: Double?
        switch selectedLensID {
        case "ultraWide": base = 13
        case "wide": base = 26
        case "telephoto": base = 52
        default: base = nil
        }
        if let base {
            return "\(Int((base * zoomFactor).rounded())) MM"
        }
        return String(format: "%.1f×", zoomFactor)
    }

    // MARK: - Orientation lock / mirror / audio input settings

    func setOrientationLock(_ lock: CameraOrientationLock) {
        orientationLock = lock
        UserDefaults.standard.set(lock.rawValue, forKey: DefaultsKey.orientationLock)
        AppDelegate.orientationMask = lock.interfaceOrientationMask
        // Ask the window scene to rotate into the locked orientation
        // (or release the lock back to automatic).
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if lock != .automatic {
                scene.requestGeometryUpdate(
                    .iOS(interfaceOrientations: lock.interfaceOrientationMask)
                ) { _ in }
            }
        }
        publishStatus(lock == .automatic ? "方向已设为自动。" : "方向已锁定为\(lock.title)。")
    }

    func setMirrorFrontCamera(_ mirrored: Bool) {
        mirrorFrontCamera = mirrored
        UserDefaults.standard.set(mirrored, forKey: DefaultsKey.mirrorFrontCamera)
        sessionQueue.async { [weak self] in
            self?.applyRecordingSettings()
        }
    }

    /// Refreshes the selectable audio inputs. Safe to call from the
    /// main thread when settings appear or the route changes.
    func refreshAudioInputs() {
        let audioSession = AVAudioSession.sharedInstance()
        // availableInputs is only populated for categories that record.
        if audioSession.category != .playAndRecord && audioSession.category != .record {
            try? audioSession.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
        }
        let inputs = (audioSession.availableInputs ?? []).map {
            AudioInputOption(id: $0.uid, name: $0.portName)
        }
        audioInputs = inputs
        if let preferred = audioSession.preferredInput {
            currentAudioInputName = preferred.portName
        } else if let current = audioSession.currentRoute.inputs.first {
            currentAudioInputName = current.portName
        } else {
            currentAudioInputName = inputs.first?.name ?? "内置麦克风"
        }
        // A previously chosen input that is no longer connected falls
        // back to automatic routing.
        if let selectedAudioInputUID,
           !inputs.contains(where: { $0.id == selectedAudioInputUID }) {
            self.selectedAudioInputUID = nil
            UserDefaults.standard.removeObject(forKey: DefaultsKey.audioInputUID)
        }
    }

    func setAudioInput(uid: String?) {
        selectedAudioInputUID = uid
        if let uid {
            UserDefaults.standard.set(uid, forKey: DefaultsKey.audioInputUID)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.audioInputUID)
        }
        applyPreferredAudioInput()
        refreshAudioInputs()
    }

    /// Applies the persisted preferred input to the audio session.
    /// Called before recording starts and when the setting changes.
    func applyPreferredAudioInput() {
        let audioSession = AVAudioSession.sharedInstance()
        guard let uid = selectedAudioInputUID else {
            try? audioSession.setPreferredInput(nil)
            return
        }
        if let port = (audioSession.availableInputs ?? []).first(where: { $0.uid == uid }) {
            do {
                try audioSession.setPreferredInput(port)
            } catch {
                publishStatus("无法切换音频输入：\(error.localizedDescription)")
            }
        }
    }

    func setExposureMode(_ mode: CameraExposureMode) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                switch mode {
                case .automatic:
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                case .manual:
                    guard device.isExposureModeSupported(.custom) else {
                        self.publishStatus("当前摄像头不支持手动曝光。")
                        return
                    }
                    device.setExposureModeCustom(
                        duration: device.exposureDuration,
                        iso: device.iso,
                        completionHandler: nil
                    )
                }

                self.exposureIsManual = mode == .manual
                if mode == .manual { self.aeAfLockActive = false }
                DispatchQueue.main.async {
                    self.exposureMode = mode
                    if mode == .manual { self.aeAfLocked = false }
                }
                self.publishDeviceSnapshot(device)
            } catch {
                self.publishStatus("曝光设置失败：\(error.localizedDescription)")
            }
        }
    }

    func setExposureTargetBias(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self,
                  let device = self.activeDevice,
                  device.isExposureModeSupported(.continuousAutoExposure) else { return }

            let lower = Double(device.minExposureTargetBias)
            let upper = Double(device.maxExposureTargetBias)
            let target = Float(min(max(value, lower), upper))
            device.setExposureTargetBias(target, completionHandler: nil)
            DispatchQueue.main.async {
                self.exposureTargetBias = Double(target)
            }
        }
    }

    func setISO(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, self.exposureIsManual, let device = self.activeDevice, device.isExposureModeSupported(.custom) else { return }
            let target = Float(min(max(value, Double(device.activeFormat.minISO)), Double(device.activeFormat.maxISO)))

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.setExposureModeCustom(
                    duration: device.exposureDuration,
                    iso: target,
                    completionHandler: nil
                )
                DispatchQueue.main.async { self.iso = Double(target) }
            } catch {
                self.publishStatus("ISO 调整失败：\(error.localizedDescription)")
            }
        }
    }

    func setShutterDuration(_ seconds: Double) {
        sessionQueue.async { [weak self] in
            guard let self, self.exposureIsManual, let device = self.activeDevice, device.isExposureModeSupported(.custom) else { return }
            let lower = max(0.0001, device.activeFormat.minExposureDuration.seconds)
            let upper = max(lower, device.activeFormat.maxExposureDuration.seconds)
            let target = min(max(seconds, lower), upper)
            let duration = CMTime(seconds: target, preferredTimescale: 1_000_000_000)

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.setExposureModeCustom(
                    duration: duration,
                    iso: device.iso,
                    completionHandler: nil
                )
                DispatchQueue.main.async { self.shutterSeconds = target }
            } catch {
                self.publishStatus("快门调整失败：\(error.localizedDescription)")
            }
        }
    }

    func setWhiteBalanceMode(_ mode: CameraWhiteBalanceMode) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                switch mode {
                case .automatic:
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                case .manual:
                    guard device.isWhiteBalanceModeSupported(.locked) else {
                        self.publishStatus("当前摄像头不支持手动白平衡。")
                        return
                    }
                    device.setWhiteBalanceModeLocked(with: device.deviceWhiteBalanceGains, completionHandler: nil)
                }
                self.whiteBalanceIsManual = mode == .manual
                DispatchQueue.main.async { self.whiteBalanceMode = mode }
            } catch {
                self.publishStatus("白平衡设置失败：\(error.localizedDescription)")
            }
        }
    }

    func setWhiteBalanceKelvin(_ kelvin: Double) {
        setWhiteBalance(temperature: kelvin, tint: whiteBalanceTint)
    }

    func setWhiteBalance(temperature kelvin: Double, tint: Double) {
        sessionQueue.async { [weak self] in
            guard let self,
                  self.whiteBalanceIsManual,
                  let device = self.activeDevice,
                  device.isWhiteBalanceModeSupported(.locked) else { return }

            let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                temperature: Float(kelvin),
                tint: Float(tint)
            )
            let requestedGains = device.deviceWhiteBalanceGains(for: values)
            let maximumGain = device.maxWhiteBalanceGain
            let gains = AVCaptureDevice.WhiteBalanceGains(
                redGain: min(max(1, requestedGains.redGain), maximumGain),
                greenGain: min(max(1, requestedGains.greenGain), maximumGain),
                blueGain: min(max(1, requestedGains.blueGain), maximumGain)
            )

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                DispatchQueue.main.async {
                    self.whiteBalanceKelvin = kelvin
                    self.whiteBalanceTint = tint
                }
            } catch {
                self.publishStatus("白平衡调整失败：\(error.localizedDescription)")
            }
        }
    }

    func setFocusMode(_ mode: CameraFocusMode) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                switch mode {
                case .automatic:
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                case .manual:
                    guard device.isLockingFocusWithCustomLensPositionSupported else {
                        self.publishStatus("当前摄像头不支持手动镜头位置控制。")
                        return
                    }
                    device.setFocusModeLocked(lensPosition: device.lensPosition, completionHandler: nil)
                }
                self.focusIsManual = mode == .manual
                if mode == .manual { self.aeAfLockActive = false }
                DispatchQueue.main.async {
                    self.focusMode = mode
                    if mode == .manual { self.aeAfLocked = false }
                }
                self.publishDeviceSnapshot(device)
            } catch {
                self.publishStatus("对焦设置失败：\(error.localizedDescription)")
            }
        }
    }

    func setFocusPosition(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, self.focusIsManual, let device = self.activeDevice, device.isLockingFocusWithCustomLensPositionSupported else { return }
            let target = Float(min(max(value, 0), 1))
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.setFocusModeLocked(lensPosition: target, completionHandler: nil)
                DispatchQueue.main.async { self.focusPosition = Double(target) }
            } catch {
                self.publishStatus("手动对焦调整失败：\(error.localizedDescription)")
            }
        }
    }

    func setCaptureFormat(_ formatID: Int) {
        sessionQueue.async { [weak self] in
            guard let self,
                  let device = self.activeDevice,
                  !self.movieOutput.isRecording,
                  device.formats.indices.contains(formatID) else { return }

            let format = device.formats[formatID]
            guard format != device.activeFormat else { return }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                // Keep the user's frame rate across resolution changes
                // when the new format supports it, like Apple's
                // retained format settings. Read it before swapping
                // the format, which can reset the frame duration.
                let currentDuration = device.activeVideoMinFrameDuration.seconds
                let currentFPS = currentDuration.isFinite && currentDuration > 0
                    ? Int((1.0 / currentDuration).rounded())
                    : 30
                let retainedFPS = savedFrameRate ?? currentFPS

                device.activeFormat = format
                let ranges = format.videoSupportedFrameRateRanges
                let candidates = [retainedFPS, 30, 24, 25, 48, 50, 60, 100, 120, 200, 240]
                let preferredFPS = candidates.first { fps in
                    ranges.contains {
                        Double(fps) >= $0.minFrameRate && Double(fps) <= $0.maxFrameRate
                    }
                } ?? Int((ranges.map(\.maxFrameRate).max() ?? 30).rounded())

                if preferredFPS > 0 {
                    let duration = CMTime(value: 1, timescale: CMTimeScale(preferredFPS))
                    device.activeVideoMinFrameDuration = duration
                    device.activeVideoMaxFrameDuration = duration
                }

                self.publishDeviceSnapshot(device)
                let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                // User-initiated change: persist resolution + fps.
                self.persistFormatPreference(
                    width: Int(dimensions.width),
                    height: Int(dimensions.height),
                    framesPerSecond: preferredFPS
                )
                self.publishStatus("拍摄格式已切换为 \(dimensions.width)×\(dimensions.height)。")
            } catch {
                self.publishStatus("切换拍摄格式失败：\(error.localizedDescription)")
            }
            // New format may change supported color spaces / stabilization.
            self.applyRecordingSettings()
        }
    }

    func setFrameRate(_ framesPerSecond: Int) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice, !self.movieOutput.isRecording else { return }
            let isSupported = device.activeFormat.videoSupportedFrameRateRanges.contains {
                Double(framesPerSecond) >= $0.minFrameRate &&
                Double(framesPerSecond) <= $0.maxFrameRate
            }
            guard isSupported, framesPerSecond > 0 else {
                self.publishStatus("当前摄像头格式不支持 \(framesPerSecond) fps。")
                return
            }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let duration = CMTime(value: 1, timescale: CMTimeScale(framesPerSecond))
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
                // User-initiated change: persist fps with the current
                // resolution so both survive relaunch.
                let dimensions = CMVideoFormatDescriptionGetDimensions(
                    device.activeFormat.formatDescription
                )
                self.persistFormatPreference(
                    width: Int(dimensions.width),
                    height: Int(dimensions.height),
                    framesPerSecond: framesPerSecond
                )
                DispatchQueue.main.async {
                    self.frameRate = framesPerSecond
                    self.status = "帧率已设置为 \(framesPerSecond) fps。"
                }
            } catch {
                self.publishStatus("帧率设置失败：\(error.localizedDescription)")
            }
            self.applyRecordingSettings()
        }
    }

    func setZoomFactor(_ value: Double) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            let upper = min(device.activeFormat.videoMaxZoomFactor, 10)
            let target = CGFloat(min(max(value, Double(device.minAvailableVideoZoomFactor)), Double(upper)))
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.videoZoomFactor = target
                DispatchQueue.main.async { self.zoomFactor = Double(target) }
            } catch {
                self.publishStatus("变焦调整失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Recording settings (codec / color space / stabilization)

    func setCodec(_ newCodec: CameraCodec) {
        sessionQueue.async { [weak self] in
            guard let self, !self.movieOutput.isRecording else { return }
            self.currentCodec = newCodec
            // Most-recent-choice-wins: H.264 cannot carry HDR/Log, so
            // picking it drops the color space back to SDR.
            if newCodec == .h264 && self.currentColorSpace != .sdr {
                self.currentColorSpace = .sdr
                self.publishStatus("H.264 不支持 HDR/Log，色彩空间已切换为 SDR。")
            }
            self.applyRecordingSettings()
        }
    }

    func setColorSpace(_ newColorSpace: CameraColorSpace) {
        sessionQueue.async { [weak self] in
            guard let self, !self.movieOutput.isRecording else { return }
            self.colorSpacePreferenceRestored = true
            self.currentColorSpace = newColorSpace
            // Most-recent-choice-wins: HDR/Log need HEVC (or ProRes), so
            // picking them while on H.264 switches the codec to HEVC.
            if newColorSpace != .sdr && self.currentCodec == .h264 {
                self.currentCodec = .hevc
                self.publishStatus("HDR/Log 需要 HEVC 编码，已自动切换。")
            }
            self.applyRecordingSettings()
        }
    }

    func setStabilization(_ newMode: CameraStabilization) {
        sessionQueue.async { [weak self] in
            guard let self, !self.movieOutput.isRecording else { return }
            self.currentStabilization = newMode
            self.applyRecordingSettings()
        }
    }

    /// Session-queue only. Validates the desired codec / color space /
    /// stabilization against what the current device, format and movie
    /// output really support, falls back honestly when a choice became
    /// unavailable (format or camera change), applies everything, then
    /// publishes state + availability and persists the resolved choices.
    private func applyRecordingSettings() {
        guard isConfigured, let device = activeDevice,
              let connection = movieOutput.connection(with: .video) else { return }
        let format = device.activeFormat

        // Codec availability comes from the movie output itself; ProRes
        // only appears on hardware that can record it.
        let outputCodecs = movieOutput.availableVideoCodecTypes
        var codecs = CameraCodec.allCases.filter { outputCodecs.contains($0.avCodecType) }
        if codecs.isEmpty { codecs = [.hevc] }
        if !codecs.contains(currentCodec) {
            currentCodec = codecs.contains(.hevc) ? .hevc : codecs[0]
            publishStatus("当前格式不支持所选编码，已切换为 \(currentCodec.title)。")
        }

        // Color spaces the active format can capture. P3 counts as SDR.
        let supportedSpaces = format.supportedColorSpaces
        var spaces: [CameraColorSpace] = []
        if supportedSpaces.contains(.sRGB) || supportedSpaces.contains(.P3_D65) {
            spaces.append(.sdr)
        }
        if supportedSpaces.contains(.HLG_BT2020) {
            spaces.append(.hdr)
        }
        if supportedSpaces.contains(.appleLog) {
            spaces.append(.log)
        }
        if spaces.isEmpty { spaces = [.sdr] }
        // No saved preference yet: default to HDR like Apple's app when
        // the format supports it. If this format cannot, keep waiting
        // for one that can instead of locking in SDR.
        if !colorSpacePreferenceRestored,
           spaces.contains(.hdr),
           currentCodec != .h264 {
            currentColorSpace = .hdr
            colorSpacePreferenceRestored = true
        }
        if !spaces.contains(currentColorSpace) {
            currentColorSpace = spaces.contains(.sdr) ? .sdr : spaces[0]
            publishStatus("当前格式不支持所选色彩空间，已切换为 \(currentColorSpace.title)。")
        }
        // Conflict left over from a format/camera change: keep the color
        // space and move the codec if possible, otherwise drop to SDR.
        if currentCodec == .h264 && currentColorSpace != .sdr {
            if codecs.contains(.hevc) {
                currentCodec = .hevc
            } else {
                currentColorSpace = .sdr
            }
        }

        // Stabilization modes the connection + format support. Off is
        // always available.
        var modes: [CameraStabilization] = [.off]
        if connection.isVideoStabilizationSupported {
            for mode in [CameraStabilization.standard, .cinematic, .cinematicExtended] {
                if format.isVideoStabilizationModeSupported(mode.avMode) {
                    modes.append(mode)
                }
            }
        }
        if !modes.contains(currentStabilization) {
            currentStabilization = modes.contains(.standard) ? .standard : .off
            publishStatus("当前格式不支持所选防抖模式，已切换为\(currentStabilization.title)。")
        }

        // Apply color space on the device.
        let targetSpace: AVCaptureColorSpace
        switch currentColorSpace {
        case .sdr:
            targetSpace = supportedSpaces.contains(.sRGB) ? .sRGB : .P3_D65
        case .hdr:
            targetSpace = .HLG_BT2020
        case .log:
            targetSpace = .appleLog
        }
        do {
            try device.lockForConfiguration()
            if device.activeColorSpace != targetSpace {
                device.activeColorSpace = targetSpace
            }
            if format.isVideoHDRSupported {
                device.automaticallyAdjustsVideoHDREnabled = false
                device.isVideoHDREnabled = currentColorSpace == .hdr
            }
            device.unlockForConfiguration()
        } catch {
            publishStatus("色彩空间设置失败：\(error.localizedDescription)")
        }

        // Apply codec + stabilization on the movie output connection.
        // Output settings must not change mid-recording; the setters and
        // format/camera switches are already blocked while recording, and
        // startRecording re-applies before capture begins.
        if !movieOutput.isRecording {
            movieOutput.setOutputSettings(
                [AVVideoCodecKey: currentCodec.avCodecType],
                for: connection
            )
            connection.preferredVideoStabilizationMode = currentStabilization.avMode
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = activePosition == .front && mirrorFrontCamera
        }

        let resolvedCodec = currentCodec
        let resolvedColorSpace = currentColorSpace
        let resolvedStabilization = currentStabilization
        let defaults = UserDefaults.standard
        defaults.set(resolvedCodec.rawValue, forKey: DefaultsKey.codec)
        // Do not persist a color space the user never chose while the
        // HDR default is still pending a capable format.
        if colorSpacePreferenceRestored {
            defaults.set(resolvedColorSpace.rawValue, forKey: DefaultsKey.colorSpace)
        }
        defaults.set(resolvedStabilization.rawValue, forKey: DefaultsKey.stabilization)
        DispatchQueue.main.async {
            self.codec = resolvedCodec
            self.colorSpace = resolvedColorSpace
            self.stabilization = resolvedStabilization
            self.availableCodecs = codecs
            self.availableColorSpaces = spaces
            self.availableStabilizationModes = modes
        }
    }

    // MARK: - Monitor tools

    func setMonitorTool(_ tool: MonitorTools, enabled: Bool) {
        var tools = monitorTools
        if enabled {
            tools.insert(tool)
        } else {
            tools.remove(tool)
        }
        guard tools != monitorTools else { return }
        monitorTools = tools
        monitorProcessor.setTools(tools)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.monitorEnabled = !tools.isEmpty
            // Toggled before the session finished configuring: keep the
            // selection; configureAndStart applies it once outputs exist.
            guard self.isConfigured else { return }
            self.updateMonitorConnection()
            if !tools.isEmpty && !self.monitorOutputAdded {
                self.monitorEnabled = false
                self.publishStatus("当前拍摄格式不支持监视工具，已保持关闭。")
                DispatchQueue.main.async { self.monitorTools = [] }
                self.monitorProcessor.setTools([])
            }
        }
    }

    /// Two-finger tap: hide/show all monitor overlays at once. Tool
    /// toggle states are preserved; frame processing keeps running so
    /// overlays reappear instantly.
    func toggleOverlaysVisibility() {
        overlaysVisible.toggle()
        publishStatus(overlaysVisible ? "监视叠层已显示。" : "监视叠层已隐藏，双指轻点恢复。")
    }

    func setPeakingSensitivity(_ value: Double) {
        peakingSensitivity = min(max(value, 0), 1)
        UserDefaults.standard.set(peakingSensitivity, forKey: DefaultsKey.peakingSensitivity)
        monitorProcessor.setPeakingSensitivity(peakingSensitivity)
    }

    func setZebraThreshold(_ value: Double) {
        zebraThreshold = min(max(value, 0.70), 1)
        UserDefaults.standard.set(zebraThreshold, forKey: DefaultsKey.zebraThreshold)
        monitorProcessor.setZebraThreshold(zebraThreshold)
    }

    func setPeakingColor(_ color: CameraPeakingColor) {
        peakingColor = color
        UserDefaults.standard.set(color.rawValue, forKey: DefaultsKey.peakingColor)
        monitorProcessor.setPeakingColor(color)
    }

    /// Portrait main-UI audio meter toggle. Turning it on starts mic
    /// metering before recording (adding the mic input if needed);
    /// turning it off stops metering unless a recording is running.
    func setPortraitAudioMeterEnabled(_ enabled: Bool) {
        guard enabled != portraitAudioMeterEnabled else { return }
        portraitAudioMeterEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.portraitAudioMeter)
        guard enabled else {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.portraitMeterEnabled = false
                self.updateAudioMeterPolling()
            }
            return
        }
        Task { [weak self] in
            guard let self else { return }
            let granted: Bool
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                granted = true
            case .notDetermined:
                granted = await AVCaptureDevice.requestAccess(for: .audio)
            default:
                granted = false
            }
            guard granted else {
                await MainActor.run {
                    self.portraitAudioMeterEnabled = false
                    UserDefaults.standard.set(false, forKey: DefaultsKey.portraitAudioMeter)
                    self.status = "没有麦克风权限，音频表无法监测。"
                }
                return
            }
            self.sessionQueue.async { [weak self] in
                guard let self else { return }
                self.portraitMeterEnabled = true
                if self.isConfigured {
                    // Metering reads the movie output's audio channels,
                    // which only exist once the mic input is in the
                    // session; add it now instead of at first record.
                    let hadMicInput = self.audioInput != nil
                    self.addMicrophoneInputIfNeeded()
                    if !hadMicInput && self.audioInput != nil {
                        self.updateMonitorConnection()
                        self.applyRecordingSettings()
                    }
                    do {
                        try AVAudioSession.sharedInstance().setCategory(
                            .playAndRecord,
                            mode: .videoRecording,
                            options: [.defaultToSpeaker]
                        )
                        try AVAudioSession.sharedInstance().setActive(true)
                        self.applyPreferredAudioInput()
                    } catch {
                        self.publishStatus("音频会话启动失败，音频表可能没有读数。")
                    }
                }
                self.updateAudioMeterPolling()
            }
        }
    }

    func setTimecodeMode(_ mode: CameraTimecodeMode) {
        timecodeMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: DefaultsKey.timecodeMode)
    }

    /// Recording capsule text honoring the timecode mode setting:
    /// elapsed since record start, or running time-of-day timecode.
    func recordingTimeText(at date: Date) -> String {
        let fps = max(frameRate, 1)
        switch timecodeMode {
        case .elapsed:
            guard let recordingStartedAt else { return "00:00:00:00" }
            let totalFrames = max(0, Int(date.timeIntervalSince(recordingStartedAt) * Double(fps)))
            let totalSeconds = totalFrames / fps
            return String(
                format: "%02d:%02d:%02d:%02d",
                totalSeconds / 3600,
                (totalSeconds % 3600) / 60,
                totalSeconds % 60,
                totalFrames % fps
            )
        case .timeOfDay:
            let components = Calendar.current.dateComponents(
                [.hour, .minute, .second, .nanosecond],
                from: date
            )
            let frames = min(fps - 1, (components.nanosecond ?? 0) * fps / 1_000_000_000)
            return String(
                format: "%02d:%02d:%02d:%02d",
                components.hour ?? 0,
                components.minute ?? 0,
                components.second ?? 0,
                frames
            )
        }
    }

    /// The preview layer reports its horizon-level rotation angle; mirror it
    /// on the data output so processed frames line up with the preview in
    /// portrait and both landscape directions.
    func setMonitorRotationAngle(_ angle: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, abs(self.monitorRotationAngle - angle) > 0.5 else { return }
            self.monitorRotationAngle = angle
            self.updateMonitorConnection()
        }
    }

    /// Session-queue only. Enables/disables frame delivery and keeps the
    /// connection rotation/mirroring matched to the preview.
    private func updateMonitorConnection() {
        guard monitorOutputAdded,
              let connection = videoDataOutput.connection(with: .video) else { return }

        if connection.isVideoRotationAngleSupported(monitorRotationAngle) {
            connection.videoRotationAngle = monitorRotationAngle
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            // The preview layer mirrors the front camera; match it so the
            // overlay does not appear flipped in selfie view.
            connection.isVideoMirrored = activePosition == .front
        }
        connection.isEnabled = monitorEnabled
    }

    func startRecording() async {
        let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let microphoneGranted: Bool
        switch audioStatus {
        case .authorized:
            microphoneGranted = true
        case .notDetermined:
            microphoneGranted = await AVCaptureDevice.requestAccess(for: .audio)
        default:
            microphoneGranted = false
        }

        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, self.session.isRunning, !self.movieOutput.isRecording else { return }

            if microphoneGranted {
                self.addMicrophoneInputIfNeeded()
            }
            self.applyRecordingSettings()

            do {
                try AVAudioSession.sharedInstance().setCategory(
                    .playAndRecord,
                    mode: .videoRecording,
                    options: [.defaultToSpeaker]
                )
                try AVAudioSession.sharedInstance().setActive(true)
                self.applyPreferredAudioInput()
            } catch {
                self.publishStatus("音频会话启动失败，将尝试继续录制：\(error.localizedDescription)")
            }

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("FinalCutCamera-\(UUID().uuidString)")
                .appendingPathExtension("mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self.recordingDelegate)
            if microphoneGranted {
                // Force-start: isRecording may not read true yet in
                // the same runloop turn as startRecording.
                self.startAudioMeterPolling()
            } else if !self.portraitMeterEnabled {
                self.stopAudioMeterPolling()
            }
            DispatchQueue.main.async {
                self.isRecording = true
                self.recordingStartedAt = Date()
                self.status = microphoneGranted ? "正在录制视频与音频…" : "正在录制视频（没有麦克风权限，视频将无声）。"
            }
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            // Metering keeps running until finishRecording, and after
            // it too if the portrait audio meter is on.
            self.movieOutput.stopRecording()
            self.publishStatus("正在完成视频文件…")
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self, !self.isConfigured else { return }

            self.session.beginConfiguration()
            self.session.sessionPreset = .inputPriority

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                let input = try? AVCaptureDeviceInput(device: device),
                self.session.canAddInput(input)
            else {
                self.session.commitConfiguration()
                self.publishStatus("无法创建后置摄像头输入。")
                return
            }

            self.session.addInput(input)
            self.videoInput = input
            self.activeDevice = device
            self.activePosition = .back
            // Deliberately pick 4K30 (or best available) instead of
            // accepting the inputPriority default format.
            self.applyPreferredFormat(to: device)

            guard self.session.canAddOutput(self.movieOutput) else {
                self.session.commitConfiguration()
                self.publishStatus("当前设备无法初始化视频录制输出。")
                return
            }
            self.session.addOutput(self.movieOutput)

            // Monitor tools (peaking / zebra / false color / histogram) read
            // frames from a data output that sits alongside the movie output.
            // Its connection stays disabled until a tool is switched on, so
            // normal shooting and recording pay nothing for it. If a format
            // cannot support both outputs, monitor tools simply stay off.
            self.videoDataOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
            self.videoDataOutput.setSampleBufferDelegate(
                self.monitorProcessor,
                queue: self.videoDataQueue
            )
            if self.session.canAddOutput(self.videoDataOutput) {
                self.session.addOutput(self.videoDataOutput)
                self.monitorOutputAdded = true
                // Applies rotation/mirroring and enables frame delivery only
                // if a monitor tool was already switched on.
                self.updateMonitorConnection()
            }

            self.session.commitConfiguration()
            self.isConfigured = true
            self.applyRecordingSettings()
            self.session.startRunning()

            // Portrait audio meter was left on: resume pre-record
            // metering (mic input + audio session) right away.
            if self.portraitMeterEnabled,
               AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                self.addMicrophoneInputIfNeeded()
                self.updateMonitorConnection()
                self.applyRecordingSettings()
                do {
                    try AVAudioSession.sharedInstance().setCategory(
                        .playAndRecord,
                        mode: .videoRecording,
                        options: [.defaultToSpeaker]
                    )
                    try AVAudioSession.sharedInstance().setActive(true)
                    self.applyPreferredAudioInput()
                } catch {
                    self.publishStatus("音频会话启动失败，音频表可能没有读数。")
                }
                self.updateAudioMeterPolling()
            }

            DispatchQueue.main.async {
                self.cameraPosition = .back
                self.deviceName = "后置摄像头"
                self.isRunning = self.session.isRunning
                self.status = self.isRunning ? "取景器已就绪。" : "相机启动失败。"
            }
            self.refreshRearLensOptions(activeDevice: device)
            self.publishDeviceSnapshot(device)
            self.refreshRecordings()
        }
    }

    private func addMicrophoneInputIfNeeded() {
        guard audioInput == nil, let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone) else { return }

        session.beginConfiguration()
        if session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }
        session.commitConfiguration()
    }

    /// Session-queue only. Metering runs while recording, or whenever
    /// the portrait audio meter is on (pre-record monitoring).
    private func updateAudioMeterPolling() {
        if movieOutput.isRecording || portraitMeterEnabled {
            if audioMeterTimer == nil {
                startAudioMeterPolling()
            }
        } else {
            stopAudioMeterPolling()
        }
    }

    private func startAudioMeterPolling() {
        stopAudioMeterPolling()
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            guard let self,
                  let connection = self.movieOutput.connections.first(where: { connection in
                    connection.inputPorts.contains(where: { $0.mediaType == .audio })
                }) else {
                DispatchQueue.main.async {
                    self?.audioLevels = [0, 0]
                    self?.audioPeaks = [0, 0]
                }
                return
            }

            let channels = Array(connection.audioChannels.prefix(2))
            let levels = channels.map { min(max((Double($0.averagePowerLevel) + 60) / 60, 0), 1) }
            let peaks = channels.map { min(max((Double($0.peakHoldLevel) + 60) / 60, 0), 1) }
            let resolvedLevels = levels.isEmpty ? [0, 0] : (levels.count == 1 ? [levels[0], levels[0]] : levels)
            let resolvedPeaks = peaks.isEmpty ? [0, 0] : (peaks.count == 1 ? [peaks[0], peaks[0]] : peaks)

            DispatchQueue.main.async {
                self.audioLevels = resolvedLevels
                self.audioPeaks = resolvedPeaks
            }
        }
        audioMeterTimer = timer
        timer.resume()
    }

    private func stopAudioMeterPolling() {
        audioMeterTimer?.cancel()
        audioMeterTimer = nil
        DispatchQueue.main.async {
            self.audioLevels = [0, 0]
            self.audioPeaks = [0, 0]
        }
    }

    /// Snapshot of the active format, captured before a camera/lens
    /// switch so the new device can match resolution / fps / HDR
    /// instead of falling back to its smallest default format.
    private struct FormatPreference {
        let width: Int
        let height: Int
        let framesPerSecond: Int
        let supportsHDR: Bool
    }

    /// Session-queue only. Records a user-chosen resolution / frame
    /// rate so it is restored on launch and camera/lens switches.
    /// Only called from setCaptureFormat / setFrameRate — automatic
    /// fallbacks must never overwrite the saved choice.
    private func persistFormatPreference(width: Int, height: Int, framesPerSecond: Int) {
        savedFormatWidth = width
        savedFormatHeight = height
        savedFrameRate = framesPerSecond
        let defaults = UserDefaults.standard
        defaults.set(width, forKey: DefaultsKey.formatWidth)
        defaults.set(height, forKey: DefaultsKey.formatHeight)
        defaults.set(framesPerSecond, forKey: DefaultsKey.frameRate)
    }

    private func currentFormatPreference() -> FormatPreference? {
        guard let device = activeDevice else { return nil }
        let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let duration = device.activeVideoMinFrameDuration.seconds
        let fps = duration.isFinite && duration > 0 ? Int((1.0 / duration).rounded()) : 30
        return FormatPreference(
            width: Int(dimensions.width),
            height: Int(dimensions.height),
            framesPerSecond: max(fps, 1),
            supportsHDR: device.activeFormat.isVideoHDRSupported
        )
    }

    /// Explicitly selects a sensible recording format. With
    /// `.inputPriority` the system default `activeFormat` can be a
    /// thumbnail-sized 192×144 format, which made the preview blurry
    /// and the remaining-time estimate absurd, so the format must
    /// always be chosen deliberately:
    ///   1. the user's saved resolution/fps, when supported,
    ///   2. match the previous resolution/fps (camera/lens switch),
    ///   3. else 3840×2160 at 30 fps, else 1920×1080 at 30 fps,
    ///   4. else the largest format up to 4K that supports 30 fps.
    /// Session-queue only. Also pins the frame duration to the
    /// chosen fps, replacing the old applyDefaultFrameRate call.
    private func applyPreferredFormat(
        to device: AVCaptureDevice,
        matching preference: FormatPreference? = nil
    ) {
        let options = Self.makeFormatOptions(for: device)
        guard !options.isEmpty else { return }

        func supportsFPS(_ option: CameraFormatOption, _ fps: Int) -> Bool {
            device.formats[option.id].videoSupportedFrameRateRanges.contains { range in
                Double(fps) >= range.minFrameRate && Double(fps) <= range.maxFrameRate
            }
        }
        // Among equal resolutions prefer HDR, then the widest field of
        // view (avoids cropped/binning variants), then higher max fps
        // so the fps picker keeps its full range.
        func best(_ candidates: [CameraFormatOption], preferHDR: Bool) -> CameraFormatOption? {
            candidates.sorted { lhs, rhs in
                if lhs.supportsHDR != rhs.supportsHDR {
                    return preferHDR ? lhs.supportsHDR : !lhs.supportsHDR
                }
                let lhsFOV = device.formats[lhs.id].videoFieldOfView
                let rhsFOV = device.formats[rhs.id].videoFieldOfView
                if lhsFOV != rhsFOV { return lhsFOV > rhsFOV }
                return lhs.maximumFrameRate > rhs.maximumFrameRate
            }.first
        }

        var chosen: CameraFormatOption?
        var chosenFPS = 30

        // The user's saved resolution/fps wins over every default,
        // including on camera/lens switches. If this device cannot
        // do it, fall through to matching/defaults below without
        // overwriting the saved preference.
        if let savedFormatWidth, let savedFormatHeight {
            let savedFPS = savedFrameRate ?? preference?.framesPerSecond ?? 30
            // Prefer the exact saved resolution + fps; if only the
            // fps is unsupported here, keep the resolution at the
            // closest sensible rate rather than dropping both.
            for fps in [savedFPS, preference?.framesPerSecond ?? 30, 30] where chosen == nil {
                let saved = options.filter { option in
                    option.width == savedFormatWidth
                        && option.height == savedFormatHeight
                        && supportsFPS(option, fps)
                }
                if let match = best(saved, preferHDR: preference?.supportsHDR ?? true) {
                    chosen = match
                    chosenFPS = fps
                }
            }
        }
        if chosen == nil, let preference {
            let matching = options.filter { option in
                option.width == preference.width
                    && option.height == preference.height
                    && supportsFPS(option, preference.framesPerSecond)
            }
            if let match = best(matching, preferHDR: preference.supportsHDR) {
                chosen = match
                chosenFPS = preference.framesPerSecond
            }
        }
        if chosen == nil {
            let fourK = options.filter { option in
                option.width == 3840 && option.height == 2160 && supportsFPS(option, 30)
            }
            chosen = best(fourK, preferHDR: true)
        }
        if chosen == nil {
            let fullHD = options.filter { option in
                option.width == 1920 && option.height == 1080 && supportsFPS(option, 30)
            }
            chosen = best(fullHD, preferHDR: true)
        }
        if chosen == nil {
            // Options are sorted by resolution descending.
            chosen = options.first { option in
                option.width * option.height <= 3840 * 2160 && supportsFPS(option, 30)
            }
        }
        if chosen == nil {
            chosen = options.first
            chosenFPS = min(30, chosen?.maximumFrameRate ?? 30)
        }
        guard let chosen, device.formats.indices.contains(chosen.id) else { return }

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = device.formats[chosen.id]
            if supportsFPS(chosen, chosenFPS) {
                let duration = CMTime(value: 1, timescale: CMTimeScale(chosenFPS))
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
            }
        } catch {
            publishStatus("无法设置拍摄格式：\(error.localizedDescription)")
        }
    }

    private func publishDeviceSnapshot(_ device: AVCaptureDevice) {
        let minISO = Double(device.activeFormat.minISO)
        let maxISO = Double(device.activeFormat.maxISO)
        let minShutter = max(0.0001, device.activeFormat.minExposureDuration.seconds)
        let maxShutter = max(minShutter, device.activeFormat.maxExposureDuration.seconds)
        let whiteBalanceValues = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains)
        let temperature = whiteBalanceValues.temperature
        let tint = whiteBalanceValues.tint
        let maxZoom = min(Double(device.activeFormat.videoMaxZoomFactor), 10)
        let minExposureBias = Double(device.minExposureTargetBias)
        let maxExposureBias = Double(device.maxExposureTargetBias)
        let currentExposureBias = Double(device.exposureTargetBias)
        let newISO = Double(device.iso)
        let newShutter = max(minShutter, device.exposureDuration.seconds)
        let newFocus = Double(device.lensPosition)
        let newZoom = Double(device.videoZoomFactor)
        let standardRates = [24, 25, 30, 48, 50, 60, 100, 120, 200, 240]
        let availableRates = standardRates.filter { fps in
            device.activeFormat.videoSupportedFrameRateRanges.contains {
                Double(fps) >= $0.minFrameRate && Double(fps) <= $0.maxFrameRate
            }
        }
        let currentDuration = device.activeVideoMinFrameDuration.seconds
        let currentFPS = currentDuration.isFinite && currentDuration > 0
            ? Int((1.0 / currentDuration).rounded())
            : 30
        let resolvedRates = availableRates.isEmpty ? [currentFPS] : availableRates
        let resolvedFPS = resolvedRates.min(by: {
            abs($0 - currentFPS) < abs($1 - currentFPS)
        }) ?? currentFPS
        let availableFormats = Self.makeFormatOptions(for: device)
        let activeFormatID = device.formats.firstIndex(of: device.activeFormat) ?? 0

        DispatchQueue.main.async {
            self.minimumISO = minISO
            self.maximumISO = max(minISO, maxISO)
            self.minimumExposureTargetBias = minExposureBias
            self.maximumExposureTargetBias = max(minExposureBias, maxExposureBias)
            self.exposureTargetBias = min(max(currentExposureBias, minExposureBias), maxExposureBias)
            self.iso = min(max(newISO, minISO), maxISO)
            self.minimumShutterSeconds = minShutter
            self.maximumShutterSeconds = maxShutter
            self.shutterSeconds = min(max(newShutter, minShutter), maxShutter)
            self.whiteBalanceKelvin = Double(temperature)
            self.whiteBalanceTint = Double(tint)
            self.focusPosition = newFocus
            self.maximumZoomFactor = max(1, maxZoom)
            self.zoomFactor = newZoom
            self.supportedFrameRates = resolvedRates
            self.frameRate = resolvedFPS
            self.formatOptions = availableFormats
            self.selectedFormatID = activeFormatID
        }
    }

    private static func makeFormatOptions(for device: AVCaptureDevice) -> [CameraFormatOption] {
        var seen = Set<String>()
        let options = device.formats.enumerated().compactMap { index, format -> CameraFormatOption? in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let width = Int(dimensions.width)
            let height = Int(dimensions.height)
            let maximumFPS = Int((format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0).rounded())
            guard width > 0, height > 0, maximumFPS > 0 else { return nil }

            let supportsHDR = format.isVideoHDRSupported
            let key = "\(width)x\(height)-\(maximumFPS)-\(supportsHDR)"
            guard seen.insert(key).inserted else { return nil }

            return CameraFormatOption(
                id: index,
                width: width,
                height: height,
                maximumFrameRate: maximumFPS,
                supportsHDR: supportsHDR
            )
        }

        // Drop thumbnail-sized formats (192×144 and friends): they are
        // never a sensible recording choice and previously became the
        // accidental default. Keep them only if a device offered
        // nothing larger.
        let usable = options.filter { $0.width >= 640 }
        let candidates = usable.isEmpty ? options : usable

        return candidates.sorted {
            let lhsPixels = $0.width * $0.height
            let rhsPixels = $1.width * $1.height
            if lhsPixels != rhsPixels { return lhsPixels > rhsPixels }
            if $0.maximumFrameRate != $1.maximumFrameRate {
                return $0.maximumFrameRate > $1.maximumFrameRate
            }
            return $0.supportsHDR && !$1.supportsHDR
        }
    }

    private func publishStatus(_ message: String) {
        DispatchQueue.main.async { self.status = message }
    }

    private func finishRecording(at temporaryURL: URL, error: Error?) {
        // Keep metering alive after recording if the portrait audio
        // meter is on; otherwise this stops the timer and zeroes it.
        sessionQueue.async { [weak self] in
            self?.updateAudioMeterPolling()
        }
        guard error == nil else {
            let message = error?.localizedDescription ?? "未知错误"
            DispatchQueue.main.async {
                self.isRecording = false
                self.recordingStartedAt = nil
                self.status = "视频录制失败：\(message)"
            }
            try? FileManager.default.removeItem(at: temporaryURL)
            return
        }

        do {
            try FileManager.default.createDirectory(
                at: recordingsDirectory,
                withIntermediateDirectories: true
            )
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let destination = recordingsDirectory
                .appendingPathComponent("Video-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(6))")
                .appendingPathExtension("mov")
            try FileManager.default.moveItem(at: temporaryURL, to: destination)

            DispatchQueue.main.async {
                self.isRecording = false
                self.recordingStartedAt = nil
                self.lastRecordingURL = destination
                self.status = "视频已保存到应用的 Recordings 文件夹。"
            }
            refreshRecordings()
            saveToPhotoLibrary(destination)
        } catch {
            DispatchQueue.main.async {
                self.isRecording = false
                self.recordingStartedAt = nil
                self.status = "视频已录制，但保存文件失败：\(error.localizedDescription)"
            }
        }
    }

    private func saveToPhotoLibrary(_ url: URL) {
        let save: () -> Void = {
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                DispatchQueue.main.async {
                    if success {
                        self.status = "录制完成，视频已保存到照片。"
                    } else if let error {
                        self.status = "视频已保存在应用内；无法写入照片：\(error.localizedDescription)"
                    } else {
                        self.status = "视频已保存在应用内；照片图库未接受写入。"
                    }
                }
            }
        }

        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized:
            save()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                if status == .authorized {
                    save()
                } else {
                    self.publishStatus("视频已保存在应用内；未获得照片图库写入权限。")
                }
            }
        default:
            publishStatus("视频已保存在应用内；未获得照片图库写入权限。")
        }
    }
}

private final class MovieRecordingDelegate: NSObject, AVCaptureFileOutputRecordingDelegate {
    private let completion: (URL, Error?) -> Void

    init(completion: @escaping (URL, Error?) -> Void) {
        self.completion = completion
    }

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didStartRecordingTo fileURL: URL,
        from connections: [AVCaptureConnection]
    ) {}

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        completion(outputFileURL, error)
    }
}
