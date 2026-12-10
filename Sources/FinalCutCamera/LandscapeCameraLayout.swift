import SwiftUI
import UIKit

private enum LandscapePanelKind {
    case monitor
    case controls
}

struct LandscapeCameraLayout: View {
    @ObservedObject var camera: CameraSession
    let onOpenMedia: () -> Void

    @State private var activePanel: LandscapePanelKind?
    @State private var selectedControl: CameraControlSection = .focus
    @State private var monitorPage = 0
    @State private var waveformEnabled = false
    @State private var peakingEnabled = false
    @State private var falseColorEnabled = false
    @State private var zebraEnabled = false
    @State private var cropEnabled = false
    @State private var aspectGuidesEnabled = false
    @State private var gridEnabled = false
    @State private var levelEnabled = false
    @State private var selectedAspectRatio = "关闭"
    @State private var isZooming = false
    @State private var zoomAtGestureStart = 1.0
    @State private var zoomDragValue: Double?
    @State private var lastZoomHardwareUpdate: TimeInterval = 0
    @State private var exposureBiasDragValue: Double?
    @State private var lastExposureBiasHardwareUpdate: TimeInterval = 0
    @State private var recordingStartedAt: Date?
    @State private var batteryPercent: Int?

    var body: some View {
        GeometryReader { geometry in
            let leftRailWidth = min(max(geometry.size.height * 0.16, 54), 68)
            let rightRailWidth = min(max(geometry.size.height * 0.23, 68), 92)

            HStack(spacing: 8) {
                leftStatusRail
                    .frame(width: leftRailWidth)

                viewfinder
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                rightActionRail
                    .frame(width: rightRailWidth)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .onChange(of: camera.isRecording) { _, isRecording in
            recordingStartedAt = isRecording ? Date() : nil
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshBatteryLevel()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            refreshBatteryLevel()
        }
    }

    private var viewfinder: some View {
        GeometryReader { geometry in
            let previewHeight = min(geometry.size.height, geometry.size.width * 9 / 16)
            let previewWidth = previewHeight * 16 / 9
            let panelWidth = min(380, previewWidth * 0.45)
            let monitorPanelHeight = min(396, previewHeight * 0.82)
            let controlsPanelHeight = min(285, previewHeight * 0.59)

            ZStack {
                CameraPreview(session: camera.session, onFocus: camera.focus(at:))
                    .contentShape(Rectangle())
                    .gesture(
                        MagnificationGesture()
                            .onChanged { scale in
                                if !isZooming {
                                    zoomAtGestureStart = camera.zoomFactor
                                    isZooming = true
                                }
                                let requestedZoom = zoomAtGestureStart * scale
                                zoomDragValue = requestedZoom
                                let now = ProcessInfo.processInfo.systemUptime
                                if lastZoomHardwareUpdate == 0 {
                                    lastZoomHardwareUpdate = now
                                } else if now - lastZoomHardwareUpdate >= 0.12 {
                                    lastZoomHardwareUpdate = now
                                    camera.setZoomFactor(requestedZoom)
                                }
                            }
                            .onEnded { _ in
                                if let finalZoom = zoomDragValue {
                                    camera.setZoomFactor(finalZoom)
                                }
                                zoomDragValue = nil
                                lastZoomHardwareUpdate = 0
                                isZooming = false
                            }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                focusGuide
                    .allowsHitTesting(false)

                monitorOverlays
                    .allowsHitTesting(false)

                if camera.isRecording {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.red.opacity(0.92), lineWidth: 2)
                        .allowsHitTesting(false)

                    TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                        Text(recordingTime(at: timeline.date))
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.red.opacity(0.82), in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .padding(.top, 10)
                    }
                    .allowsHitTesting(false)
                }

                VStack {
                    HStack(alignment: .top) {
                        deviceInfoCard
                        Spacer(minLength: 0)
                        Button {
                            selectedControl = .format
                            togglePanel(.controls)
                        } label: {
                            Image(systemName: "sun.max")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 43, height: 43)
                                .background(.black.opacity(0.42), in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("相机设置")
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)

                HStack {
                    Spacer()
                    lensSelector
                        .padding(.trailing, 65)
                }
                .frame(maxHeight: .infinity)
                .allowsHitTesting(activePanel == nil)

                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        inPreviewToolRail
                    }
                    Spacer(minLength: 0)
                }
                .padding(.trailing, 9)

                if activePanel == .monitor {
                    LandscapeMonitorPanel(
                        page: $monitorPage,
                        waveformEnabled: $waveformEnabled,
                        peakingEnabled: $peakingEnabled,
                        falseColorEnabled: $falseColorEnabled,
                        zebraEnabled: $zebraEnabled,
                        cropEnabled: $cropEnabled,
                        aspectGuidesEnabled: $aspectGuidesEnabled,
                        gridEnabled: $gridEnabled,
                        levelEnabled: $levelEnabled,
                        selectedAspectRatio: $selectedAspectRatio,
                        onClose: { closePanel() }
                    )
                    .frame(width: panelWidth, height: monitorPanelHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 13)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(3)
                }

                if activePanel == .controls {
                    LandscapeControlsPanel(
                        camera: camera,
                        selectedSection: $selectedControl,
                        onClose: { closePanel() }
                    )
                    .frame(width: panelWidth, height: controlsPanelHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 13)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(3)
                }

                if !camera.isRunning {
                    Text(camera.status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(12)
                }
            }
            .frame(width: previewWidth, height: previewHeight)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }


    private func recordingTime(at date: Date) -> String {
        guard let recordingStartedAt else { return "00:00:00" }
        let fps = max(camera.frameRate, 1)
        let totalFrames = max(0, Int(date.timeIntervalSince(recordingStartedAt) * Double(fps)))
        let totalSeconds = totalFrames / fps
        let frames = totalFrames % fps
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d:%02d", hours, minutes, seconds, frames)
    }

    private var leftStatusRail: some View {
        VStack(spacing: 7) {
            metricPill(camera.exposureMode == .automatic
                ? String(format: "%+.1f EV", camera.exposureTargetBias)
                : shutterAngleLabel, symbol: "timer")
            metricPill("ISO \(Int(camera.iso.rounded()))", symbol: "camera.aperture")
            metricPill(camera.focusMode == .automatic ? "AF" : "MF", symbol: "viewfinder")
            metricPill("\(Int(camera.whiteBalanceKelvin.rounded()))K", symbol: "thermometer.medium")
            metricPill(String(format: "%+.0f", camera.whiteBalanceTint), symbol: "drop")

            Spacer(minLength: 0)

            Circle()
                .fill(camera.isRunning ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
                .shadow(color: camera.isRunning ? .green.opacity(0.6) : .clear, radius: 5)

            Spacer(minLength: 0)

            exposureBiasSlider
                .opacity(camera.exposureMode == .automatic ? 1 : 0.35)
                .disabled(camera.exposureMode != .automatic)
                .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private var rightActionRail: some View {
        VStack(spacing: 12) {
            railButton("arrow.triangle.2.circlepath") {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)

            Spacer(minLength: 0)

            railButton("viewfinder.circle") {
                selectedControl = .focus
                togglePanel(.controls)
            }

            Button {
                if camera.isRecording {
                    camera.stopRecording()
                } else {
                    Task { await camera.startRecording() }
                }
            } label: {
                Circle()
                    .stroke(.white.opacity(0.86), lineWidth: 2.5)
                    .frame(width: 60, height: 60)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.red)
                                .frame(width: 23, height: 23)
                        } else {
                            Circle()
                                .fill(Color(red: 0.86, green: 0.12, blue: 0.09))
                                .frame(width: 48, height: 48)
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(!camera.isRunning)
            .opacity(camera.isRunning ? 1 : 0.45)
            .accessibilityLabel(camera.isRecording ? "停止录制" : "开始录制")

            Spacer(minLength: 0)

            railButton("photo.on.rectangle") {
                onOpenMedia()
            }
        }
        .frame(maxHeight: .infinity)
        .padding(.vertical, 6)
    }

    private var inPreviewToolRail: some View {
        VStack(spacing: 0) {
            previewToolButton("camera.aperture") {
                selectedControl = .format
                togglePanel(.controls)
            }
            previewToolDivider
            previewToolButton("square.stack.3d.up") {
                monitorPage = 0
                togglePanel(.monitor)
            }
            previewToolDivider
            previewToolButton("slider.horizontal.3") {
                selectedControl = .exposure
                togglePanel(.controls)
            }
        }
        .padding(.vertical, 7)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(.black.opacity(0.34)))
                .overlay(Capsule().stroke(.white.opacity(0.08), lineWidth: 1))
        }
    }

    private var previewToolDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .frame(width: 24, height: 1)
            .padding(.vertical, 3)
    }

    private var focusGuide: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Color.yellow.opacity(0.55))
                .frame(height: 1)
            Circle()
                .stroke(.white.opacity(0.55), lineWidth: 1)
                .frame(width: 11, height: 11)
                .background(Circle().fill(.black.opacity(0.22)))
            Rectangle()
                .fill(Color.yellow.opacity(0.55))
                .frame(height: 1)
        }
        .padding(.horizontal, 38)
    }

    @ViewBuilder
    private var monitorOverlays: some View {
        GeometryReader { geometry in
            ZStack {
                if cropEnabled {
                    let cropHeight = min(geometry.size.height, geometry.size.width / 2.35)
                    let maskHeight = max(0, (geometry.size.height - cropHeight) / 2)
                    VStack(spacing: 0) {
                        Color.black.opacity(0.34).frame(height: maskHeight)
                        Spacer(minLength: 0)
                        Color.black.opacity(0.34).frame(height: maskHeight)
                    }
                    Rectangle()
                        .stroke(.white.opacity(0.58), lineWidth: 1)
                        .frame(width: geometry.size.width, height: cropHeight)
                }

                if aspectGuidesEnabled && selectedAspectRatio != "关闭" {
                    Rectangle()
                        .stroke(.white.opacity(0.52), lineWidth: 1)
                        .aspectRatio(selectedAspectRatioValue, contentMode: .fit)
                        .frame(maxWidth: geometry.size.width - 42, maxHeight: geometry.size.height - 30)
                }

                if gridEnabled {
                    Path { path in
                        let w = geometry.size.width
                        let h = geometry.size.height
                        for fraction in [1.0 / 3.0, 2.0 / 3.0] {
                            path.move(to: CGPoint(x: w * fraction, y: 0))
                            path.addLine(to: CGPoint(x: w * fraction, y: h))
                            path.move(to: CGPoint(x: 0, y: h * fraction))
                            path.addLine(to: CGPoint(x: w, y: h * fraction))
                        }
                    }
                    .stroke(.white.opacity(0.28), lineWidth: 0.7)
                }

                if levelEnabled {
                    HStack(spacing: 5) {
                        Rectangle().fill(.yellow.opacity(0.75)).frame(width: 34, height: 1)
                        Circle().stroke(.yellow.opacity(0.8), lineWidth: 1).frame(width: 7, height: 7)
                        Rectangle().fill(.yellow.opacity(0.75)).frame(width: 34, height: 1)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
            }
        }
    }

    private var deviceInfoCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "iphone")
                    .font(.system(size: 10, weight: .medium))
                Text("iPhone")
                    .font(.system(size: 11, weight: .medium))
                Spacer(minLength: 4)
                Image(systemName: "battery.50percent")
                    .font(.system(size: 13, weight: .medium))
                Text(batteryPercent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
            }
            Text(camera.isRecording ? "正在录制" : (camera.isRunning ? "准备拍摄" : "正在启动相机"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
            Text(formatSummary)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.54))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: 184, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.black.opacity(0.47))
                }
        }
    }

    private var formatSummary: String {
        let resolution: String
        let hdr: Bool
        if let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID }) {
            resolution = option.width >= 3800 ? "4K" : (option.width >= 1900 ? "1080p" : "\(option.width)×\(option.height)")
            hdr = option.supportsHDR
        } else {
            resolution = "视频"
            hdr = false
        }
        return "\(resolution) · \(camera.frameRate) fps" + (hdr ? " · HDR" : "")
    }

    private var lensSelector: some View {
        VStack(spacing: 5) {
            ForEach(camera.lensOptions) { lens in
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    Text(lens.title.replacingOccurrences(of: " ", with: "\n"))
                        .font(.system(size: camera.selectedLensID == lens.id ? 11 : 10, weight: camera.selectedLensID == lens.id ? .bold : .medium, design: .rounded))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .yellow : .white.opacity(0.76))
                        .frame(width: 40, height: 38)
                        .background(camera.selectedLensID == lens.id ? .black.opacity(0.7) : .black.opacity(0.28), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
            }
        }
    }


    private var exposureBiasSlider: some View {
        GeometryReader { geometry in
            let lower = camera.minimumExposureTargetBias
            let upper = max(lower + 0.01, camera.maximumExposureTargetBias)
            let displayedBias = exposureBiasDragValue ?? camera.exposureTargetBias
            let fraction = min(max((displayedBias - lower) / (upper - lower), 0), 1)

            ZStack {
                Capsule()
                    .fill(.white.opacity(0.18))
                    .frame(width: 3)

                Capsule()
                    .fill(Color.green.opacity(0.86))
                    .frame(width: 3, height: max(4, geometry.size.height * fraction))
                    .frame(maxHeight: .infinity, alignment: .bottom)

                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                    .offset(y: (0.5 - fraction) * max(0, geometry.size.height - 8))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let normalized = min(max(1 - gesture.location.y / max(geometry.size.height, 1), 0), 1)
                        let nextBias = min(max(lower + normalized * (upper - lower), lower), upper)
                        exposureBiasDragValue = nextBias
                        let now = ProcessInfo.processInfo.systemUptime
                        if lastExposureBiasHardwareUpdate == 0 {
                            lastExposureBiasHardwareUpdate = now
                        } else if now - lastExposureBiasHardwareUpdate >= 0.12 {
                            lastExposureBiasHardwareUpdate = now
                            camera.setExposureTargetBias(nextBias)
                        }
                    }
                    .onEnded { _ in
                        if let finalBias = exposureBiasDragValue {
                            camera.setExposureTargetBias(finalBias)
                        }
                        exposureBiasDragValue = nil
                        lastExposureBiasHardwareUpdate = 0
                    }
            )
        }
        .frame(width: 18, height: 84)
        .accessibilityLabel("曝光补偿")
    }

    private func refreshBatteryLevel() {
        let level = UIDevice.current.batteryLevel
        batteryPercent = level >= 0 ? Int((level * 100).rounded()) : nil
    }

    private var shutterAngleLabel: String {
        let angle = max(1, min(360, 360 * camera.shutterSeconds * Double(max(camera.frameRate, 1))))
        return "\(Int(angle.rounded()))°"
    }

    private var selectedAspectRatioValue: CGFloat {
        switch selectedAspectRatio {
        case "正方形": return 1
        case "4:3": return 4.0 / 3.0
        case "16:9": return 16.0 / 9.0
        case "2.35:1": return 2.35
        default: return 16.0 / 9.0
        }
    }

    private func metricPill(_ value: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.white.opacity(0.52))
            Text(value)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.yellow.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 6)
        .frame(width: 62, height: 24)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.06), lineWidth: 0.7))
    }

    private func railButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.11), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func previewToolButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 43, height: 43)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func togglePanel(_ panel: LandscapePanelKind) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            activePanel = activePanel == panel ? nil : panel
        }
    }

    private func closePanel() {
        withAnimation(.easeOut(duration: 0.2)) {
            activePanel = nil
        }
    }
}
