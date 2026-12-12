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
                            Image(systemName: "sun.max")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(width: 46, height: 46)
                                .background(.black.opacity(0.42), in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("相机设置")
                    }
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
            VStack(spacing: 7) {
                metricPill(camera.exposureMode == .automatic
                    ? String(format: "%+.1f EV", camera.exposureTargetBias)
                    : shutterAngleLabel, symbol: "timer")
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetExposure() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .exposure
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("曝光设置，双击重置")
                metricPill(camera.focusMode == .automatic ? "AF" : "MF", symbol: "viewfinder")
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetFocus() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .focus
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("对焦设置，双击重置")
                metricPill("\(Int(camera.whiteBalanceKelvin.rounded()))K", symbol: "thermometer.medium")
                    .gesture(
                        TapGesture(count: 2)
                            .onEnded { camera.resetWhiteBalance() }
                            .exclusively(before: TapGesture().onEnded {
                                selectedControl = .whiteBalance
                                togglePanel(.controls)
                            })
                    )
                    .accessibilityLabel("白平衡设置，双击重置")
                metricPill(String(format: "%+.0f", camera.whiteBalanceTint), symbol: "drop")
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
            .padding(.leading, 32)

            Spacer(minLength: 8)

            Circle()
                .fill(camera.isRunning ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
                .shadow(color: camera.isRunning ? .green.opacity(0.6) : .clear, radius: 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 22)

            Spacer(minLength: 8)

            audioLevelMeter
                .offset(x: 24)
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
                Circle()
                    .stroke(.white.opacity(0.92), lineWidth: 4)
                    .frame(width: 56, height: 56)
                    .overlay {
                        if camera.isRecording {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.red)
                                .frame(width: 30, height: 30)
                        } else {
                            Circle()
                                .fill(Color(red: 0.88, green: 0.10, blue: 0.08))
                                .frame(width: 48, height: 48)
                        }
                    }
                    .shadow(color: .black.opacity(0.38), radius: 9, y: 3)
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
        .padding(.vertical, 9)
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
        .frame(width: 170, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.black.opacity(0.47))
                }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
        VStack(spacing: 3) {
            ForEach(camera.lensOptions) { lens in
                Button {
                    camera.switchRearLens(lens.id)
                } label: {
                    Text(lens.title.replacingOccurrences(of: " ", with: "\n"))
                        .font(.system(size: camera.selectedLensID == lens.id ? 11 : 10, weight: camera.selectedLensID == lens.id ? .bold : .medium, design: .rounded))
                        .foregroundStyle(camera.selectedLensID == lens.id ? .yellow : .white.opacity(0.76))
                        .frame(width: 44, height: 44)
                        .background(camera.selectedLensID == lens.id ? .black.opacity(0.76) : .black.opacity(0.38), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(camera.selectedLensID == lens.id ? 0.20 : 0.10), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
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
        .frame(width: 50, height: 16, alignment: .leading)
        .background(.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.06), lineWidth: 0.7))
        .contentShape(Capsule())
    }

    private func railButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 50, height: 50)
                .background(.white.opacity(0.11), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func previewToolButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 23, weight: .medium))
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
