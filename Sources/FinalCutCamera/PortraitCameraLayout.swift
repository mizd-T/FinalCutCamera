import Combine
import SwiftUI
import UIKit

/// Portrait camera layout matching Apple's Final Cut Camera: status pills
/// and storage/format card at the top, focal-length and lens selector above
/// the toolbar, thumbnail / record / flip-camera along the bottom.
///
/// Manual controls and settings open as sheets (owned by CameraScreen);
/// the monitor panel slides up in-layout above the bottom bar so the record
/// button stays reachable while it is open.
struct PortraitCameraLayout: View {
    @ObservedObject var camera: CameraSession
    /// Passed from CameraScreen's outer GeometryReader, which respects
    /// the safe area so these insets are real (top ≈59 with Dynamic
    /// Island); the canvas itself is full-screen.
    let safeAreaInsets: EdgeInsets
    let onOpenMedia: () -> Void
    let onOpenControls: (CameraControlSection) -> Void
    let onOpenSettings: () -> Void

    @State private var monitorPanelOpen = false
    @State private var monitorPage = 0
    @State private var cropEnabled = false
    @State private var aspectGuidesEnabled = false
    @State private var selectedAspectRatio = "关闭"
    @State private var batteryPercent: Int?
    @State private var isCharging = false
    @State private var freeBytes: Int64 = 0
    @State private var toastMessage: String?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                guideOverlays
                    .allowsHitTesting(false)

                if camera.monitorTools.contains(.histogram) {
                    HistogramView(model: camera.monitorModel)
                        .frame(width: 152, height: 86)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 16)
                        // Clear of the meter / lens / toolbar / bottom rows.
                        .padding(.bottom, bottomStackHeight + 14)
                        .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    statusPills
                        .padding(.top, max(safeAreaInsets.top, 8) + 4)

                    infoCard
                        .padding(.top, 10)

                    if camera.isRecording {
                        recordingTimeCapsule
                            .padding(.top, 10)
                    }

                    Spacer(minLength: 12)

                    focalAndMeterRow
                        .padding(.bottom, 10)

                    if camera.lensOptions.count > 1 {
                        lensSelector
                            .padding(.bottom, 12)
                    }

                    toolbarRow
                        .padding(.bottom, 14)

                    bottomRow
                        .padding(.bottom, max(safeAreaInsets.bottom, 8) + 6)
                }
                .padding(.horizontal, 16)
                .frame(width: geometry.size.width, height: geometry.size.height)

                if monitorPanelOpen {
                    LandscapeMonitorPanel(
                        page: $monitorPage,
                        waveformEnabled: toolBinding(.histogram),
                        peakingEnabled: toolBinding(.peaking),
                        falseColorEnabled: toolBinding(.falseColor),
                        zebraEnabled: toolBinding(.zebra),
                        cropEnabled: $cropEnabled,
                        aspectGuidesEnabled: $aspectGuidesEnabled,
                        gridEnabled: $camera.gridEnabled,
                        levelEnabled: $camera.levelEnabled,
                        selectedAspectRatio: $selectedAspectRatio,
                        onClose: { closeMonitorPanel() }
                    )
                    .frame(width: min(360, geometry.size.width - 24), height: 392)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    // Sit above the bottom row so record stays tappable.
                    .padding(.bottom, max(safeAreaInsets.bottom, 8) + 102)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(3)
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.62), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .zIndex(4)
                }

                if !camera.isRunning {
                    Text(camera.status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 16)
                        .padding(.bottom, bottomStackHeight + 14)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshBatteryLevel()
            refreshFreeSpace()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            refreshBatteryLevel()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            refreshBatteryLevel()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            refreshFreeSpace()
        }
        .onChange(of: camera.isRecording) { _, _ in
            refreshFreeSpace()
        }
    }

    /// Approximate height of the stacked bottom controls, used to float the
    /// histogram / status capsule clear of them.
    private var bottomStackHeight: CGFloat {
        // meter row + lens selector + toolbar + bottom row + spacings
        camera.lensOptions.count > 1 ? 262 : 214
    }

    // MARK: - Top status pills

    private var statusPills: some View {
        HStack(spacing: 7) {
            statusPill(
                value: camera.exposureMode == .automatic
                    ? String(format: "%+.1fEV", camera.exposureTargetBias)
                    : shutterAngleLabel,
                symbol: "timer",
                isManual: camera.exposureMode == .manual
            ) { onOpenControls(.exposure) }

            statusPill(
                value: camera.focusMode == .automatic ? "AF" : "MF",
                symbol: "viewfinder",
                isManual: camera.focusMode == .manual
            ) { onOpenControls(.focus) }

            statusPill(
                value: "\(Int(camera.whiteBalanceKelvin.rounded()))K",
                symbol: "thermometer.medium",
                isManual: camera.whiteBalanceMode == .manual
            ) { onOpenControls(.whiteBalance) }

            statusPill(
                value: String(format: "%+.0f", camera.whiteBalanceTint),
                symbol: "drop",
                isManual: camera.whiteBalanceMode == .manual
            ) { onOpenControls(.whiteBalance) }
        }
    }

    private func statusPill(
        value: String,
        symbol: String,
        isManual: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Text(value)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(isManual ? .yellow : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.black.opacity(0.5), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var shutterAngleLabel: String {
        let angle = max(1, min(360, 360 * camera.shutterSeconds * Double(max(camera.frameRate, 1))))
        return "\(Int(angle.rounded()))°"
    }

    // MARK: - Storage / format / battery card

    private var infoCard: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(remainingTimeText)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("可用空间")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(width: 1, height: 38)

            VStack(alignment: .trailing, spacing: 5) {
                Text(formatSummary)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Image(systemName: batterySymbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(batteryPercent.map { "\($0)%" } ?? "—")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .layoutPriority(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 340)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.black.opacity(0.47))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(.white.opacity(0.08), lineWidth: 1)
                }
        }
    }

    private var formatSummary: String {
        let codecAndColor = "\(camera.codec.title) · \(camera.colorSpace.title)"
        guard let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID }) else {
            return "\(camera.frameRate) · \(codecAndColor)"
        }
        let resolution = option.width >= 3800 ? "4K" : (option.width >= 1900 ? "1080p" : (option.width >= 1260 ? "720p" : "\(option.width)×\(option.height)"))
        return "\(resolution) · \(camera.frameRate) · \(codecAndColor)"
    }

    private var batterySymbol: String {
        if isCharging { return "battery.100percent.bolt" }
        guard let batteryPercent else { return "battery.50percent" }
        switch batteryPercent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// Estimated remaining recording time from free space and a bitrate
    /// model for the current format (≈0.18 bits/pixel/frame HEVC,
    /// ×1.6 H.264, ×12 ProRes, +15% when recording HDR).
    private var remainingTimeText: String {
        guard freeBytes > 0 else { return "—" }
        let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID })
        let width = Double(option?.width ?? 3840)
        let height = Double(option?.height ?? 2160)
        var bitrate = width * height * Double(max(camera.frameRate, 1)) * 0.18
        bitrate *= camera.codec.bitrateMultiplier
        if camera.colorSpace == .hdr { bitrate *= 1.15 }
        guard bitrate > 0 else { return "—" }

        let totalSeconds = Double(freeBytes) * 8 / bitrate
        let totalMinutes = Int(totalSeconds / 60)
        if totalMinutes < 1 { return "不足1分钟" }
        if totalMinutes < 60 { return "\(totalMinutes)分钟" }
        // Cap absurd estimates (tiny format / huge free space) the way
        // pro cameras do instead of showing thousands of hours.
        if totalMinutes >= 100 * 60 { return "99+小时" }
        return "\(totalMinutes / 60)小时\(totalMinutes % 60)分钟"
    }

    private func refreshBatteryLevel() {
        let level = UIDevice.current.batteryLevel
        batteryPercent = level >= 0 ? Int((level * 100).rounded()) : nil
        let state = UIDevice.current.batteryState
        isCharging = state == .charging || state == .full
    }

    private func refreshFreeSpace() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            freeBytes = capacity
        } else if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
                  let free = attributes[.systemFreeSize] as? NSNumber {
            freeBytes = free.int64Value
        }
    }

    // MARK: - Recording time

    private var recordingTimeCapsule: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            HStack(spacing: 7) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text(recordingTime(at: timeline.date))
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Color.red.opacity(0.82), in: Capsule())
        }
        .allowsHitTesting(false)
    }

    private func recordingTime(at date: Date) -> String {
        guard let startedAt = camera.recordingStartedAt else { return "00:00:00:00" }
        let fps = max(camera.frameRate, 1)
        let totalFrames = max(0, Int(date.timeIntervalSince(startedAt) * Double(fps)))
        let totalSeconds = totalFrames / fps
        let frames = totalFrames % fps
        return String(
            format: "%02d:%02d:%02d:%02d",
            totalSeconds / 3600,
            (totalSeconds % 3600) / 60,
            totalSeconds % 60,
            frames
        )
    }

    // MARK: - Focal length + audio meter

    private var focalAndMeterRow: some View {
        HStack(alignment: .bottom, spacing: 12) {
            audioMeter
            Spacer(minLength: 8)
            Text(focalLengthText)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
        }
    }

    /// Effective focal length: selected lens base (from its "26 mm" title)
    /// scaled by digital zoom. Front camera has no lens options, so the
    /// zoom factor is shown instead of inventing a focal length.
    private var focalLengthText: String {
        guard let lens = camera.lensOptions.first(where: { $0.id == camera.selectedLensID }),
              let base = Double(lens.title.filter { $0.isNumber }) else {
            return String(format: "%.1f×", camera.zoomFactor)
        }
        return "\(Int((base * camera.zoomFactor).rounded())) MM"
    }

    private var audioMeter: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<2, id: \.self) { index in
                let level = camera.audioLevels.indices.contains(index) ? camera.audioLevels[index] : 0
                let peak = camera.audioPeaks.indices.contains(index) ? camera.audioPeaks[index] : 0
                let barColor: Color = level > 0.88 ? .red : (level > 0.68 ? .yellow : .green)

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.white.opacity(0.16))
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(3, geometry.size.width * min(max(level, 0), 1)))
                        Rectangle()
                            .fill(.white.opacity(0.9))
                            .frame(width: 2, height: 7)
                            .offset(x: min(max(peak, 0), 1) * max(geometry.size.width - 2, 0))
                    }
                }
                .frame(height: 5)
            }
        }
        .frame(width: 128)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("录音音量电平")
        .accessibilityValue(camera.isRecording ? "正在监测麦克风输入" : "开始录制后显示音量")
    }

    // MARK: - Lens selector

    private var lensSelector: some View {
        HStack(spacing: 6) {
            ForEach(camera.lensOptions) { lens in
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    Text(lens.title.replacingOccurrences(of: " ", with: ""))
                        .font(.system(
                            size: 13,
                            weight: camera.selectedLensID == lens.id ? .bold : .medium,
                            design: .rounded
                        ))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .yellow : .white.opacity(0.78))
                        .frame(minWidth: 52, minHeight: 36)
                        .background(
                            camera.selectedLensID == lens.id ? .black.opacity(0.78) : .black.opacity(0.42),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                .white.opacity(camera.selectedLensID == lens.id ? 0.22 : 0.10),
                                lineWidth: 1
                            )
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
            }
        }
    }

    // MARK: - Toolbar

    private var toolbarRow: some View {
        HStack(spacing: 22) {
            toolbarButton("rectangle.3.group", label: "多机位", isActive: false) {
                showToast("多机位尚未实现")
            }
            toolbarButton("slider.horizontal.3", label: "手动控制", isActive: false) {
                onOpenControls(.exposure)
            }
            toolbarButton(
                "square.stack.3d.up",
                label: "监视工具",
                isActive: monitorPanelOpen || !camera.monitorTools.isEmpty || camera.gridEnabled || camera.levelEnabled
            ) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    monitorPanelOpen.toggle()
                }
            }
            toolbarButton("gearshape", label: "设置", isActive: false) {
                onOpenSettings()
            }
        }
    }

    private func toolbarButton(
        _ symbol: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isActive ? .yellow : .white.opacity(0.92))
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.5), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Bottom row

    private var bottomRow: some View {
        HStack(alignment: .center) {
            Button {
                onOpenMedia()
            } label: {
                Group {
                    if let thumbnail = camera.lastRecordingThumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black.opacity(0.5))
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("媒体库")

            Spacer()

            Button {
                if camera.isRecording {
                    camera.stopRecording()
                } else {
                    Task { await camera.startRecording() }
                }
            } label: {
                Circle()
                    .stroke(.white, lineWidth: 4)
                    .frame(width: 78, height: 78)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.red)
                                .frame(width: 27, height: 27)
                        } else {
                            Circle()
                                .fill(Color(red: 0.88, green: 0.10, blue: 0.08))
                                .frame(width: 62, height: 62)
                        }
                    }
                    .shadow(color: .black.opacity(0.38), radius: 9, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(!camera.isRunning)
            .opacity(camera.isRunning ? 1 : 0.45)
            .accessibilityLabel(camera.isRecording ? "停止录制" : "开始录制")

            Spacer()

            Button {
                camera.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 54, height: 54)
                    .background(.black.opacity(0.5), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)
            .accessibilityLabel("切换摄像头")
        }
    }

    // MARK: - Guide overlays (grid / level / crop / aspect)

    @ViewBuilder
    private var guideOverlays: some View {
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

                if camera.gridEnabled {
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

                if camera.levelEnabled {
                    HStack(spacing: 5) {
                        Rectangle().fill(.yellow.opacity(0.75)).frame(width: 34, height: 1)
                        Circle().stroke(.yellow.opacity(0.8), lineWidth: 1).frame(width: 7, height: 7)
                        Rectangle().fill(.yellow.opacity(0.75)).frame(width: 34, height: 1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
        }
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

    // MARK: - Helpers

    private func toolBinding(_ tool: MonitorTools) -> Binding<Bool> {
        Binding(
            get: { camera.monitorTools.contains(tool) },
            set: { camera.setMonitorTool(tool, enabled: $0) }
        )
    }

    private func closeMonitorPanel() {
        withAnimation(.easeOut(duration: 0.2)) {
            monitorPanelOpen = false
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeOut(duration: 0.18)) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeOut(duration: 0.25)) {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}

/// Settings sheet opened from the portrait gear button: format / frame
/// rate / lens plus real codec, color space and stabilization pickers
/// limited to what the current device and format support.
struct PortraitSettingsView: View {
    @ObservedObject var camera: CameraSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.white.opacity(0.32))
                .frame(width: 36, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 14)

            HStack {
                Text("设置")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.yellow)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    settingsCard(title: "拍摄格式") {
                        settingRow(title: "分辨率") {
                            Picker("分辨率", selection: Binding(
                                get: { camera.selectedFormatID },
                                set: { camera.setCaptureFormat($0) }
                            )) {
                                ForEach(camera.formatOptions) { option in
                                    Text(option.title).tag(option.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                            .disabled(camera.isRecording || camera.formatOptions.isEmpty)
                        }

                        rowDivider

                        VStack(alignment: .leading, spacing: 9) {
                            Text("帧率")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                            Picker("帧率", selection: Binding(
                                get: { camera.frameRate },
                                set: { camera.setFrameRate($0) }
                            )) {
                                ForEach(camera.supportedFrameRates, id: \.self) { fps in
                                    Text("\(fps)").tag(fps)
                                }
                            }
                            .pickerStyle(.segmented)
                            .tint(.yellow)
                            .disabled(camera.isRecording)
                        }
                        .padding(.vertical, 6)
                    }

                    if camera.lensOptions.count > 1 {
                        settingsCard(title: "镜头") {
                            ForEach(Array(camera.lensOptions.enumerated()), id: \.element.id) { index, lens in
                                if index > 0 { rowDivider }
                                Button {
                                    camera.switchRearLens(lens.id)
                                } label: {
                                    HStack {
                                        Text(lens.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(.white.opacity(0.92))
                                        Spacer()
                                        if camera.selectedLensID == lens.id {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.yellow)
                                        }
                                    }
                                    .frame(minHeight: 40)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(camera.isRecording)
                            }
                        }
                    }

                    settingsCard(title: "录制") {
                        settingRow(title: "编码") {
                            Picker("编码", selection: Binding(
                                get: { camera.codec },
                                set: { camera.setCodec($0) }
                            )) {
                                ForEach(camera.availableCodecs) { codec in
                                    Text(codec.title).tag(codec)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                            .disabled(camera.isRecording)
                        }
                        rowDivider
                        settingRow(title: "色彩空间") {
                            Picker("色彩空间", selection: Binding(
                                get: { camera.colorSpace },
                                set: { camera.setColorSpace($0) }
                            )) {
                                ForEach(camera.availableColorSpaces) { space in
                                    Text(space.title).tag(space)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                            .disabled(camera.isRecording)
                        }
                        rowDivider
                        settingRow(title: "防抖") {
                            Picker("防抖", selection: Binding(
                                get: { camera.stabilization },
                                set: { camera.setStabilization($0) }
                            )) {
                                ForEach(camera.availableStabilizationModes) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                            .disabled(camera.isRecording)
                        }
                        if camera.stabilization.cropsFrame {
                            Text("电影防抖会裁切画面边缘，视角略变窄。")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.48))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                        }
                    }

                    Text(recordingSettingsNote)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.48))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.035, green: 0.035, blue: 0.04))
        .preferredColorScheme(.dark)
    }

    /// Honest availability note: options the hardware cannot do (ProRes,
    /// Log) are absent from the pickers rather than shown disabled.
    private var recordingSettingsNote: String {
        var notes: [String] = []
        if !camera.availableCodecs.contains(.proRes) {
            notes.append("当前设备不支持 ProRes 编码")
        }
        if !camera.availableColorSpaces.contains(.log) {
            notes.append("当前设备不支持 Log 色彩空间")
        }
        if notes.isEmpty {
            return "HDR/Log 需要 HEVC 或 ProRes 编码；选择 H.264 时色彩空间自动切回 SDR。"
        }
        return notes.joined(separator: "；") + "。HDR 需要 HEVC 编码，选择 H.264 时色彩空间自动切回 SDR。"
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .frame(height: 1)
    }

    private func settingsCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                .white.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
        }
    }

    private func settingRow<Value: View>(
        title: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 12)
            value()
        }
        .frame(minHeight: 42)
    }
}
