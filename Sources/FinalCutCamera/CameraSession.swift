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
    @Published private(set) var monitorTools: MonitorTools = []
    /// Pure-SwiftUI guide overlays, shared by portrait and landscape so
    /// they survive rotation like the frame-processed monitor tools.
    @Published var gridEnabled = false
    @Published var levelEnabled = false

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
    private var notificationObservers: [NSObjectProtocol] = []
    private var thumbnailSourceURL: URL?

    private lazy var recordingDelegate = MovieRecordingDelegate { [weak self] url, error in
        self?.finishRecording(at: url, error: error)
    }

    var recordingsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    override init() {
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
                guard let self else { return }
                self.sessionQueue.async {
                    guard self.isConfigured, !self.session.isRunning else { return }
                    self.session.startRunning()
                    DispatchQueue.main.async {
                        self.isRunning = self.session.isRunning
                        self.status = self.isRunning ? "相机已恢复。" : "相机恢复失败，请重新打开取景器。"
                    }
                }
            }
        )
        // Create the monitor processor now, on one thread, rather than
        // lazily from whichever queue touches it first.
        _ = monitorProcessor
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
            self.exposureIsManual = false
            self.whiteBalanceIsManual = false
            self.focusIsManual = false
            self.session.commitConfiguration()
            self.updateMonitorConnection()
            self.applyDefaultFrameRate(to: device)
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
            self.exposureIsManual = false
            self.whiteBalanceIsManual = false
            self.focusIsManual = false
            self.session.commitConfiguration()
            self.updateMonitorConnection()
            self.applyDefaultFrameRate(to: device)
            self.publishDeviceSnapshot(device)
            DispatchQueue.main.async {
                self.selectedLensID = lensID
                self.exposureMode = .automatic
                self.whiteBalanceMode = .automatic
                self.focusMode = .automatic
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
                DispatchQueue.main.async { self.exposureMode = mode }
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
                DispatchQueue.main.async { self.focusMode = mode }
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

                device.activeFormat = format
                let ranges = format.videoSupportedFrameRateRanges
                let candidates = [30, 24, 25, 48, 50, 60, 100, 120, 200, 240]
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
                self.publishStatus("拍摄格式已切换为 \(dimensions.width)×\(dimensions.height)。")
            } catch {
                self.publishStatus("切换拍摄格式失败：\(error.localizedDescription)")
            }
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
                DispatchQueue.main.async {
                    self.frameRate = framesPerSecond
                    self.status = "帧率已设置为 \(framesPerSecond) fps。"
                }
            } catch {
                self.publishStatus("帧率设置失败：\(error.localizedDescription)")
            }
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

            do {
                try AVAudioSession.sharedInstance().setCategory(
                    .playAndRecord,
                    mode: .videoRecording,
                    options: [.defaultToSpeaker]
                )
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                self.publishStatus("音频会话启动失败，将尝试继续录制：\(error.localizedDescription)")
            }

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("FinalCutCamera-\(UUID().uuidString)")
                .appendingPathExtension("mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self.recordingDelegate)
            if microphoneGranted {
                self.startAudioMeterPolling()
            } else {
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
            self.stopAudioMeterPolling()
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
            self.applyDefaultFrameRate(to: device)
            self.isConfigured = true
            self.session.startRunning()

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

    private func startAudioMeterPolling() {
        stopAudioMeterPolling()
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            guard let self, self.movieOutput.isRecording,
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

    private func applyDefaultFrameRate(to device: AVCaptureDevice) {
        let candidates = [30, 24, 25, 48, 50, 60, 120, 240]
        let supported = candidates.filter { fps in
            device.activeFormat.videoSupportedFrameRateRanges.contains {
                Double(fps) >= $0.minFrameRate && Double(fps) <= $0.maxFrameRate
            }
        }
        guard let preferredFPS = supported.first else { return }

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let duration = CMTime(value: 1, timescale: CMTimeScale(preferredFPS))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        } catch {
            publishStatus("无法设置默认帧率：\(error.localizedDescription)")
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

        return options.sorted {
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
        stopAudioMeterPolling()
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
