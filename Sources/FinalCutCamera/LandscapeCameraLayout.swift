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
    @State private var batteryPercent: Int?
    @State private var freeBytes: Int64 = 0
    @State private var zoomSliderOpen = false
    @State private var infoCardMinimized = false
    @State private var histogramMinimized = false
    @State private var paradeMinimized = false

    var body: some View {
        GeometryReader { geometry in
            let leftRailWidth = min(max(geometry.size.height * 0.21, 72), 90)
            let rightRailWidth = min(max(geometry.size.height * 0.21, 72), 90)

            HStack(spacing: 8) {
                leftStatusRail
                    .frame(width: leftRailWidth)

                viewfinder
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                rightActionRail
                    .frame(width: rightRailWidth)
                    .offset(x: -7.5)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.clear)
        .preferredColorScheme(.dark)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshBatteryLevel()
            refreshFreeSpace()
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
                // Frame-processed monitor overlay (peaking / zebra / false
                // color) sits directly above the preview, below the guides.
                if camera.overlaysVisible && camera.monitorTools.needsOverlayImage {
                    MonitorOverlayView(model: camera.monitorModel)
                }

                if camera.overlaysVisible {
                    focusGuide
                        .allowsHitTesting(false)

                    monitorOverlays
                        .allowsHitTesting(false)
                }

                if camera.overlaysVisible {
                    scopeCards
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(12)
                }

                if camera.isRecording {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.red.opacity(0.92), lineWidth: 2)
                        .allowsHitTesting(false)

                    TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                        Text(camera.recordingTimeText(at: timeline.date))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.5), in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .padding(.top, 10)
                    }
                    .allowsHitTesting(false)
                }

                VStack {
                    viewfinderTopBar
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .padding(.trailing, 16)
                .padding(.top, 7)
                .padding(.bottom, 10)

                HStack {
                    Spacer()
                    lensSelector
                        .padding(.trailing, 80)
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
                .padding(.trailing, 14)

                if zoomSliderOpen {
                    ZoomSliderView(camera: camera, height: min(200, previewHeight - 130))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.leading, 14)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .zIndex(2)
                }

                if activePanel == .monitor {
                    LandscapeMonitorPanel(
                        page: $monitorPage,
                        waveformEnabled: toolBinding(.histogram),
                        paradeEnabled: toolBinding(.parade),
                        peakingEnabled: toolBinding(.peaking),
                        falseColorEnabled: toolBinding(.falseColor),
                        zebraEnabled: toolBinding(.zebra),
                        cropEnabled: $camera.cropEnabled,
                        aspectGuidesEnabled: $camera.aspectGuidesEnabled,
                        gridEnabled: $camera.gridEnabled,
                        levelEnabled: $camera.levelEnabled,
                        selectedAspectRatio: $camera.selectedAspectRatio,
                        peakingColor: Binding(
                            get: { camera.peakingColor },
                            set: { camera.setPeakingColor($0) }
                        ),
                        portraitAudioMeterEnabled: Binding(
                            get: { camera.portraitAudioMeterEnabled },
                            set: { camera.setPortraitAudioMeterEnabled($0) }
                        ),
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



    private var leftStatusRail: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                metricPill(camera.exposureMode == .automatic
                    ? String(format: "%.1fEV", camera.exposureTargetBias)
                    : shutterAngleLabel, symbol: "plusminus.circle",
                    isManual: camera.exposureMode == .manual)
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetExposure() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .exposure
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("曝光设置，双击重置")
                metricPill(camera.focusMode == .automatic ? "AF" : "MF", symbol: "viewfinder",
                    isManual: camera.focusMode == .manual)
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetFocus() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .focus
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("对焦设置，双击重置")
                metricPill("\(Int(camera.whiteBalanceKelvin.rounded()))K", symbol: "thermometer.medium",
                    isManual: camera.whiteBalanceMode == .manual)
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetWhiteBalance() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .whiteBalance
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("白平衡设置，双击重置")
                metricPill(String(format: "%.0f", camera.whiteBalanceTint), symbol: "drop",
                    isManual: camera.whiteBalanceMode == .manual)
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetWhiteBalance() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .whiteBalance
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("色调设置，双击重置")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)

            Spacer(minLength: 8)

            audioLevelMeter
                .padding(.leading, 14)
        }
        .frame(maxHeight: .infinity)
    }

    private var rightActionRail: some View {
        VStack(spacing: 0) {
            railButton("arrow.triangle.2.circlepath") {
                camera.switchCamera()
            }
            .disabled(camera.isRecording || !camera.isRunning)
            .opacity(camera.isRecording || !camera.isRunning ? 0.4 : 1)

            Spacer(minLength: 0)

            Button {
                if camera.isRecording {
                    camera.stopRecording()
                } else {
                    Task { await camera.startRecording() }
                }
            } label: {
                Group {
                    if camera.isRecording {
                        Circle()
                            .fill(Color(white: 0.14).opacity(0.9))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.red)
                                    .frame(width: 24, height: 24)
                            }
                    } else {
                        Circle()
                            .fill(Color(red: 0.92, green: 0.08, blue: 0.06))
                            .overlay {
                                Circle().stroke(.black.opacity(0.35), lineWidth: 1)
                            }
                    }
                }
                .frame(width: 64, height: 64)
                .contentShape(Circle())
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
        VStack(spacing: 2) {
            previewToolButton("viewfinder") {
                selectedControl = .focus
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
            previewToolDivider
            previewToolButton("magnifyingglass") {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    zoomSliderOpen.toggle()
                }
            }
        }
        .padding(.vertical, 6)
        .frame(width: 48)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(.black.opacity(0.38)))
                .overlay(Capsule().stroke(.white.opacity(0.10), lineWidth: 1))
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
                if camera.cropEnabled {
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

                if camera.aspectGuidesEnabled && camera.selectedAspectRatio != "关闭" {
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
                    LevelIndicatorView(model: camera.levelModel)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
        }
    }

    private var deviceInfoCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "iphone")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text("iPhone")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 6)
                Image(systemName: batterySymbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Text(batteryPercent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(remainingTimeText)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(formatSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(width: 196, alignment: .leading)
        .background(
            Color.black.opacity(0.45),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            // Tapping the recording details opens format settings,
            // like Apple's app.
            selectedControl = .format
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                activePanel = .controls
            }
        }
        // Swipe up minimizes into a pill; plain tap still opens
        // format settings.
        .simultaneousGesture(minimizeSwipe { infoCardMinimized = true })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("录制详情，轻点打开格式设置，上滑最小化")
        .accessibilityValue(formatSummary)
    }

    private var formatSummary: String {
        let resolution: String
        if let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID }) {
            resolution = option.width >= 3800 ? "4K" : (option.width >= 1900 ? "1080p" : (option.width >= 1260 ? "720p" : "\(option.width)×\(option.height)"))
        } else {
            resolution = "视频"
        }
        return "\(resolution) · \(camera.frameRate) · \(camera.codec.title) · \(camera.colorSpace.title)"
    }

    private var lensSelector: some View {
        VStack(spacing: 6) {
            ForEach(camera.lensOptions) { lens in
                let millimeters = lens.title.filter { $0.isNumber }
                let isSelected = camera.selectedLensID == lens.id
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    if isSelected {
                        VStack(spacing: 0) {
                            Text(millimeters)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                            Text("MM")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(.yellow)
                        .frame(width: 46, height: 46)
                        .background(Color(white: 0.14).opacity(0.9), in: Circle())
                        .contentShape(Circle())
                    } else {
                        Text(millimeters)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
                .accessibilityLabel("镜头 \(lens.title)")
            }
        }
    }


    private var audioLevelMeter: some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<2, id: \.self) { index in
                    let level = camera.audioLevels.indices.contains(index) ? camera.audioLevels[index] : 0
                    let peak = camera.audioPeaks.indices.contains(index) ? camera.audioPeaks[index] : 0
                    let barColor: Color = level > 0.88 ? .red : (level > 0.68 ? .yellow : .green)

                    ZStack(alignment: .bottom) {
                        Capsule()
                            .fill(.white.opacity(0.14))
                            .frame(width: 5, height: geometry.size.height)

                        Capsule()
                            .fill(barColor)
                            .frame(width: 5, height: max(2, geometry.size.height * level))

                        Capsule()
                            .fill(.white.opacity(0.9))
                            .frame(width: 9, height: 2)
                            .offset(y: -min(max(peak, 0), 1) * geometry.size.height)
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, 3)
            .padding(.vertical, 5)
            .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("录音音量电平")
            .accessibilityValue(camera.isRecording ? "正在监测麦克风输入" : "开始录制后显示音量")
        }
        .frame(width: 34, height: 86)
    }

    /// Info card (or minimized pill) + settings button across the
    /// top of the viewfinder. Extracted from the viewfinder ZStack
    /// to keep that expression within the type checker's budget.
    private var viewfinderTopBar: some View {
        HStack(alignment: .top) {
            if infoCardMinimized {
                MinimizedOverlayPill(
                    title: "iPhone · \(batteryPercent.map { "\($0)%" } ?? "—")",
                    symbol: "iphone"
                ) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                        infoCardMinimized = false
                    }
                }
            } else {
                deviceInfoCard
                    .transition(.scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            Button {
                selectedControl = .format
                togglePanel(.controls)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .frame(width: 44, height: 44)
                    .background(Color(white: 0.14).opacity(0.9), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("相机设置")
        }
    }

    /// Histogram / parade cards stacked bottom-left, each swiping up
    /// into a pill (Apple 2.4 swipe-to-minimize overlays).
    @ViewBuilder
    private var scopeCards: some View {
        VStack(alignment: .leading, spacing: 8) {
            if camera.monitorTools.contains(.parade) {
                if paradeMinimized {
                    MinimizedOverlayPill(title: "列示图", symbol: "waveform.path.ecg") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                            paradeMinimized = false
                        }
                    }
                } else {
                    ParadeView(model: camera.monitorModel)
                        .frame(width: 152, height: 86)
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .simultaneousGesture(minimizeSwipe { paradeMinimized = true })
                        .transition(.scale(scale: 0.85, anchor: .bottomLeading).combined(with: .opacity))
                }
            }
            if camera.monitorTools.contains(.histogram) {
                if histogramMinimized {
                    MinimizedOverlayPill(title: "直方图", symbol: "chart.bar.xaxis") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                            histogramMinimized = false
                        }
                    }
                } else {
                    HistogramView(model: camera.monitorModel)
                        .frame(width: 152, height: 86)
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .simultaneousGesture(minimizeSwipe { histogramMinimized = true })
                        .transition(.scale(scale: 0.85, anchor: .bottomLeading).combined(with: .opacity))
                }
            }
        }
        .frame(width: 152, alignment: .leading)
    }

    private func minimizeSwipe(_ minimize: @escaping () -> Void) -> some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { gesture in
                if gesture.translation.height < -28 {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                        minimize()
                    }
                }
            }
    }

    private func refreshBatteryLevel() {
        let level = UIDevice.current.batteryLevel
        batteryPercent = level >= 0 ? Int((level * 100).rounded()) : nil
    }

    private var batterySymbol: String {
        guard let batteryPercent else { return "battery.50percent" }
        switch batteryPercent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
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

    /// Same estimate + Apple "2h 45m" format as the portrait card.
    private var remainingTimeText: String {
        guard freeBytes > 0 else { return "—" }
        let option = camera.formatOptions.first(where: { $0.id == camera.selectedFormatID })
        let width = Double(option?.width ?? 3840)
        let height = Double(option?.height ?? 2160)
        var bitrate = width * height * Double(max(camera.frameRate, 1)) * 0.18
        bitrate *= camera.codec.bitrateMultiplier
        if camera.colorSpace == .hdr { bitrate *= 1.15 }
        guard bitrate > 0 else { return "—" }
        let totalMinutes = Int(Double(freeBytes) * 8 / bitrate / 60)
        if totalMinutes < 1 { return "<1m" }
        if totalMinutes < 60 { return "\(totalMinutes)m" }
        if totalMinutes >= 100 * 60 { return "99+h" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }

    private var shutterAngleLabel: String {
        let angle = max(1, min(360, 360 * camera.shutterSeconds * Double(max(camera.frameRate, 1))))
        return "\(Int(angle.rounded()))°"
    }

    private var selectedAspectRatioValue: CGFloat {
        switch camera.selectedAspectRatio {
        case "正方形": return 1
        case "4:3": return 4.0 / 3.0
        case "16:9": return 16.0 / 9.0
        case "2.35:1": return 2.35
        default: return 16.0 / 9.0
        }
    }

    private func metricPill(_ value: String, symbol: String, isManual: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isManual ? .yellow : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .frame(width: 68, height: 26, alignment: .leading)
        .background(Color(white: 0.14).opacity(0.9), in: Capsule())
        .contentShape(Capsule())
    }

    private func railButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white.opacity(0.95))
                .frame(width: 48, height: 48)
                .background(Color(white: 0.14).opacity(0.9), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func previewToolButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Frame-processed monitor tools live on the session so they survive
    /// rotation and drive the capture pipeline; the panel still binds Bool.
    private func toolBinding(_ tool: MonitorTools) -> Binding<Bool> {
        Binding(
            get: { camera.monitorTools.contains(tool) },
            set: { camera.setMonitorTool(tool, enabled: $0) }
        )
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
