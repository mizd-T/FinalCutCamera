import Combine
import SwiftUI
import UIKit

/// Shared portrait geometry so CameraScreen (preview + monitor overlay)
/// and PortraitCameraLayout (chrome) agree on the inset preview card:
/// black background, status pills above the card, toolbar overlapping
/// the card's bottom edge, record row on black below.
enum PortraitPreviewGeometry {
    static let sideMargin: CGFloat = 12
    static let cornerRadius: CGFloat = 26
    static let pillsHeight: CGFloat = 30
    static let toolbarHeight: CGFloat = 56
    static let bottomRowHeight: CGFloat = 72

    static func pillsTop(safeAreaInsets: EdgeInsets) -> CGFloat {
        max(safeAreaInsets.top, 8) + 6
    }

    static func bottomPad(safeAreaInsets: EdgeInsets) -> CGFloat {
        max(safeAreaInsets.bottom, 12)
    }

    static func toolbarBottom(fullSize: CGSize, safeAreaInsets: EdgeInsets) -> CGFloat {
        fullSize.height - bottomPad(safeAreaInsets: safeAreaInsets) - bottomRowHeight - 12
    }

    static func toolbarCenterY(fullSize: CGSize, safeAreaInsets: EdgeInsets) -> CGFloat {
        toolbarBottom(fullSize: fullSize, safeAreaInsets: safeAreaInsets) - toolbarHeight / 2
    }

    static func bottomRowCenterY(fullSize: CGSize, safeAreaInsets: EdgeInsets) -> CGFloat {
        fullSize.height - bottomPad(safeAreaInsets: safeAreaInsets) - bottomRowHeight / 2
    }

    static func previewRect(fullSize: CGSize, safeAreaInsets: EdgeInsets) -> CGRect {
        let top = pillsTop(safeAreaInsets: safeAreaInsets) + pillsHeight + 10
        // The toolbar overlaps the card's bottom edge: its lower part
        // hangs ~14pt below the card, as in Apple's layout.
        let bottom = toolbarBottom(fullSize: fullSize, safeAreaInsets: safeAreaInsets) - 14
        return CGRect(
            x: sideMargin,
            y: top,
            width: max(0, fullSize.width - sideMargin * 2),
            height: max(0, bottom - top)
        )
    }
}

/// Portrait camera layout matching Apple's Final Cut Camera: black
/// background, inset rounded preview card, status pills above it,
/// compact info card inside its top-left, focal selector and toolbar
/// at its bottom edge, thumbnail / record / flip on black below.
///
/// Manual controls and settings open as sheets (owned by CameraScreen);
/// the monitor panel slides up in-layout above the bottom row so the
/// record button stays reachable while it is open.
struct PortraitCameraLayout: View {
    @ObservedObject var camera: CameraSession
    /// Passed from CameraScreen's outer GeometryReader, which respects
    /// the safe area so these insets are real (top ≈59 with Dynamic
    /// Island); the canvas itself is full-screen.
    let safeAreaInsets: EdgeInsets
    let onOpenMedia: () -> Void
    let onOpenControls: (CameraControlSection) -> Void
    let onOpenSettings: () -> Void
    /// Tapping the info card opens format quick settings, like
    /// tapping the recording details in Apple's app.
    let onOpenFormat: () -> Void

    @State private var monitorPanelOpen = false
    @State private var monitorPage = 0
    @State private var batteryPercent: Int?
    @State private var isCharging = false
    @State private var freeBytes: Int64 = 0
    @State private var toastMessage: String?
    @State private var zoomSliderOpen = false
    /// Swipe-minimized overlay cards (Apple 2.4); tap the pill to
    /// expand again. Per-card state, independent of tool toggles.
    @State private var infoCardMinimized = false
    @State private var histogramMinimized = false
    @State private var paradeMinimized = false

    /// Dark chrome color used by Apple's pills / cards / toolbar.
    private var chromeColor: Color { Color(white: 0.16).opacity(0.92) }

    var body: some View {
        GeometryReader { geometry in
            let fullSize = geometry.size
            let previewRect = PortraitPreviewGeometry.previewRect(
                fullSize: fullSize,
                safeAreaInsets: safeAreaInsets
            )

            ZStack {
                // Guides are clipped to the preview card.
                guideOverlays
                    .frame(width: previewRect.width, height: previewRect.height)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: PortraitPreviewGeometry.cornerRadius,
                            style: .continuous
                        )
                    )
                    .position(x: previewRect.midX, y: previewRect.midY)
                    .allowsHitTesting(false)

                // Scope cards stack bottom-left inside the preview,
                // clear of the focal selector; each swipes up into a
                // pill and taps back open.
                if camera.overlaysVisible {
                    scopeCards
                        .position(
                            x: previewRect.minX + 12 + 76,
                            y: previewRect.maxY - 150
                        )
                }

                statusPills
                    .frame(width: max(0, fullSize.width - 32))
                    .position(
                        x: fullSize.width / 2,
                        y: PortraitPreviewGeometry.pillsTop(safeAreaInsets: safeAreaInsets)
                            + PortraitPreviewGeometry.pillsHeight / 2
                    )

                infoCardArea(previewRect: previewRect)

                if camera.isRecording {
                    recordingTimeCapsule
                        .position(x: previewRect.maxX - 72, y: previewRect.minY + 26)
                }

                // Tally light: red border around the preview card while
                // recording, like Apple's recording indicator.
                if camera.isRecording {
                    RoundedRectangle(
                        cornerRadius: PortraitPreviewGeometry.cornerRadius,
                        style: .continuous
                    )
                    .stroke(Color.red.opacity(0.92), lineWidth: 2.5)
                    .frame(width: previewRect.width, height: previewRect.height)
                    .position(x: previewRect.midX, y: previewRect.midY)
                    .allowsHitTesting(false)
                }

                focalSelector
                    .position(x: fullSize.width / 2, y: previewRect.maxY - 76)

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        zoomSliderOpen.toggle()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(zoomSliderOpen ? .yellow : .white.opacity(0.95))
                        .frame(width: 44, height: 44)
                        .background(chromeColor, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .position(x: previewRect.maxX - 36, y: previewRect.maxY - 76)
                .accessibilityLabel("连续变焦")

                if zoomSliderOpen {
                    ZoomSliderView(camera: camera, height: 200)
                        .position(
                            x: previewRect.maxX - 44,
                            y: previewRect.maxY - 76 - 190
                        )
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                        .zIndex(2)
                }

                toolbarRow
                    .frame(
                        width: max(0, fullSize.width - 40),
                        height: PortraitPreviewGeometry.toolbarHeight
                    )
                    .position(
                        x: fullSize.width / 2,
                        y: PortraitPreviewGeometry.toolbarCenterY(
                            fullSize: fullSize,
                            safeAreaInsets: safeAreaInsets
                        )
                    )

                bottomRow
                    .frame(
                        width: max(0, fullSize.width - 48),
                        height: PortraitPreviewGeometry.bottomRowHeight
                    )
                    .position(
                        x: fullSize.width / 2,
                        y: PortraitPreviewGeometry.bottomRowCenterY(
                            fullSize: fullSize,
                            safeAreaInsets: safeAreaInsets
                        )
                    )

                if monitorPanelOpen {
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
                        onClose: { closeMonitorPanel() }
                    )
                    .frame(width: min(360, fullSize.width - 24), height: 392)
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
                        .padding(
                            .bottom,
                            fullSize.height - previewRect.maxY + 58
                        )
                }
            }
            .frame(width: fullSize.width, height: fullSize.height)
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

    /// Info card (or its minimized pill) plus the optional stereo
    /// audio meter under it. Extracted from `body` to keep the main
    /// ZStack expression within the type checker's budget.
    @ViewBuilder
    private func infoCardArea(previewRect: CGRect) -> some View {
        if infoCardMinimized {
            MinimizedOverlayPill(
                title: "iPhone · \(batteryPercent.map { "\($0)%" } ?? "—")",
                symbol: "iphone"
            ) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    infoCardMinimized = false
                }
            }
            .position(x: previewRect.minX + 12 + 62, y: previewRect.minY + 12 + 15)
        } else {
            infoCard
                .frame(width: min(212, previewRect.width * 0.58), height: 96)
                .position(
                    x: previewRect.minX + 12 + min(212, previewRect.width * 0.58) / 2,
                    y: previewRect.minY + 12 + 48
                )
                .transition(.scale(scale: 0.9, anchor: .topLeading).combined(with: .opacity))
        }

        // Optional stereo audio meter under the info card,
        // toggled in settings Tools / monitor panel.
        if camera.portraitAudioMeterEnabled {
            portraitAudioMeter
                .frame(width: min(212, previewRect.width * 0.58), height: 42)
                .position(
                    x: previewRect.minX + 12 + min(212, previewRect.width * 0.58) / 2,
                    y: previewRect.minY + 12 + (infoCardMinimized ? 38 : 104) + 21
                )
        }
    }

    // MARK: - Top status pills (spread across the full width)

    private var statusPills: some View {
        HStack(spacing: 0) {
            statusPill(
                value: camera.exposureMode == .automatic
                    ? String(format: "%.1fEV", camera.exposureTargetBias)
                    : shutterAngleLabel,
                symbol: "plusminus.circle",
                isManual: camera.exposureMode == .manual,
                reset: { camera.resetExposure() }
            ) { onOpenControls(.exposure) }

            Spacer(minLength: 6)

            statusPill(
                value: camera.focusMode == .automatic ? "AF" : "MF",
                symbol: "viewfinder",
                isManual: camera.focusMode == .manual,
                reset: { camera.resetFocus() }
            ) { onOpenControls(.focus) }

            Spacer(minLength: 6)

            statusPill(
                value: "\(Int(camera.whiteBalanceKelvin.rounded()))K",
                symbol: "thermometer.medium",
                isManual: camera.whiteBalanceMode == .manual,
                reset: { camera.resetWhiteBalance() }
            ) { onOpenControls(.whiteBalance) }

            Spacer(minLength: 6)

            statusPill(
                value: String(format: "%.0f", camera.whiteBalanceTint),
                symbol: "drop",
                isManual: camera.whiteBalanceMode == .manual,
                reset: { camera.resetWhiteBalance() }
            ) { onOpenControls(.whiteBalance) }
        }
    }

    /// Single tap opens the control; double tap resets it to auto,
    /// matching Apple's double-tap-to-reset behavior.
    private func statusPill(
        value: String,
        symbol: String,
        isManual: Bool,
        reset: @escaping () -> Void,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(isManual ? .yellow : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 9)
        .frame(height: PortraitPreviewGeometry.pillsHeight)
        .background(chromeColor, in: Capsule())
        .contentShape(Capsule())
        .gesture(
            TapGesture(count: 2)
                .onEnded { reset() }
                .exclusively(before: TapGesture().onEnded { action() })
        )
    }

    private var shutterAngleLabel: String {
        let angle = max(1, min(360, 360 * camera.shutterSeconds * Double(max(camera.frameRate, 1))))
        return "\(Int(angle.rounded()))°"
    }

    // MARK: - Compact info card inside preview top-left

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "iphone")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Text("iPhone")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 6)
                Image(systemName: batterySymbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isCharging ? .green : .white.opacity(0.85))
                Text(batteryPercent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }

            // Always rendered: the previous full-width card gave the
            // right column layoutPriority(1) + maxWidth .infinity, which
            // starved this column to zero width and hid the text.
            Text(remainingTimeText)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(formatSummary)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            chromeColor,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture { onOpenFormat() }
        // Swipe up minimizes into a pill; plain tap still opens
        // format settings (distance threshold separates them).
        .simultaneousGesture(minimizeSwipe { infoCardMinimized = true })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("录制详情，轻点打开格式设置，上滑最小化")
        .accessibilityValue("\(remainingTimeText)，\(formatSummary)")
    }

    /// Compact stereo meter for the portrait main UI: L/R horizontal
    /// bars with peak ticks, same scale/colors as landscape/settings.
    private var portraitAudioMeter: some View {
        VStack(spacing: 6) {
            portraitAudioMeterRow(label: "L", index: 0)
            portraitAudioMeterRow(label: "R", index: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            chromeColor,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("录音音量电平")
    }

    private func portraitAudioMeterRow(label: String, index: Int) -> some View {
        let level = camera.audioLevels.indices.contains(index) ? camera.audioLevels[index] : 0
        let peak = camera.audioPeaks.indices.contains(index) ? camera.audioPeaks[index] : 0
        return HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 12)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                    Capsule()
                        .fill(level > 0.88 ? Color.red : (level > 0.68 ? Color.yellow : Color.green))
                        .frame(width: max(3, geometry.size.width * level))
                    Rectangle()
                        .fill(.white.opacity(0.9))
                        .frame(width: 2, height: 10)
                        .offset(x: min(max(peak, 0), 1) * max(0, geometry.size.width - 2))
                }
            }
            .frame(height: 7)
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
                Text(camera.recordingTimeText(at: timeline.date))
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.82), in: Capsule())
        }
        .allowsHitTesting(false)
    }


    // MARK: - Focal selector (plain number / selected dark circle)

    @ViewBuilder
    private var focalSelector: some View {
        if camera.lensOptions.count > 1 {
            HStack(spacing: 18) {
                ForEach(camera.lensOptions) { lens in
                    let millimeters = lens.title.filter { $0.isNumber }
                    let isSelected = camera.selectedLensID == lens.id
                    Button {
                        camera.switchRearLens(lens.id)
                    } label: {
                        if isSelected {
                            VStack(spacing: 0) {
                                Text(millimeters)
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                Text("MM")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(.yellow)
                            .frame(width: 54, height: 54)
                            .background(chromeColor, in: Circle())
                            .contentShape(Circle())
                        } else {
                            Text(millimeters)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(camera.isRecording)
                    .accessibilityLabel("镜头 \(lens.title)")
                }
            }
        } else {
            // Front camera: no lens options; show zoom in the same
            // selected-circle style instead of inventing a focal length.
            VStack(spacing: 0) {
                Text(String(format: "%.1f", camera.zoomFactor))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("×")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.yellow)
            .frame(width: 54, height: 54)
            .background(chromeColor, in: Circle())
            .allowsHitTesting(false)
        }
    }

    // MARK: - Toolbar overlapping the preview bottom edge

    private var toolbarRow: some View {
        HStack(spacing: 12) {
            toolbarCircle("rectangle.3.group", label: "多机位", isActive: false) {
                showToast("多机位尚未实现")
            }

            HStack(spacing: 0) {
                toolbarCapsuleButton(
                    "switch.2",
                    label: "手动控制",
                    isActive: false
                ) {
                    onOpenControls(.exposure)
                }
                toolbarCapsuleButton(
                    "square.stack.3d.up",
                    label: "监视工具",
                    isActive: monitorPanelOpen && monitorPage == 0
                        || !camera.monitorTools.isEmpty
                ) {
                    toggleMonitorPanel(page: 0)
                }
                // Third slot: overlays page (grid / level / crop guides).
                toolbarCapsuleButton(
                    "square.grid.3x3",
                    label: "叠层工具",
                    isActive: monitorPanelOpen && monitorPage == 1
                        || camera.gridEnabled || camera.levelEnabled
                ) {
                    toggleMonitorPanel(page: 1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: PortraitPreviewGeometry.toolbarHeight)
            .background(chromeColor, in: Capsule())

            toolbarCircle("gearshape", label: "设置", isActive: false) {
                onOpenSettings()
            }
        }
    }

    private func toolbarCircle(
        _ symbol: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(isActive ? .yellow : .white.opacity(0.95))
                .frame(
                    width: PortraitPreviewGeometry.toolbarHeight,
                    height: PortraitPreviewGeometry.toolbarHeight
                )
                .background(chromeColor, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func toolbarCapsuleButton(
        _ symbol: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(isActive ? .yellow : .white.opacity(0.95))
                .frame(maxWidth: .infinity)
                .frame(height: PortraitPreviewGeometry.toolbarHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func toggleMonitorPanel(page: Int) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            if monitorPanelOpen && monitorPage == page {
                monitorPanelOpen = false
            } else {
                monitorPage = page
                monitorPanelOpen = true
            }
        }
    }

    // MARK: - Bottom row on black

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
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(chromeColor)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
                .contentShape(Circle())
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
                if camera.isRecording {
                    Circle()
                        .fill(chromeColor)
                        .frame(width: 68, height: 68)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.red)
                                .frame(width: 26, height: 26)
                        }
                        .contentShape(Circle())
                } else {
                    Circle()
                        .fill(Color(red: 0.92, green: 0.08, blue: 0.06))
                        .frame(width: 68, height: 68)
                        .overlay {
                            Circle().stroke(.black.opacity(0.35), lineWidth: 1)
                        }
                        .contentShape(Circle())
                }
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
                    .foregroundStyle(.white.opacity(0.95))
                    .frame(width: 56, height: 56)
                    .background(chromeColor, in: Circle())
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
        // Two-finger tap hides every guide at once without clearing
        // the individual toggles.
        if camera.overlaysVisible {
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

    // MARK: - Scope cards (histogram / parade, swipe to minimize)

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

    /// Swipe up on a card minimizes it into a pill. Simultaneous with
    /// taps so tap actions (e.g. info card opening format settings)
    /// still fire on a plain tap; the distance threshold keeps the
    /// two apart.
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

/// Settings sheet opened from the portrait gear button, organized
/// like Apple's three pages: 偏好设置 / 工具 / 音频.
struct PortraitSettingsView: View {
    @ObservedObject var camera: CameraSession
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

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
            .padding(.bottom, 12)

            Picker("设置页面", selection: $page) {
                Text("偏好设置").tag(0)
                Text("工具").tag(1)
                Text("音频").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    switch page {
                    case 1:
                        toolsPage
                    case 2:
                        audioPage
                    default:
                        preferencesPage
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.035, green: 0.035, blue: 0.04))
        .preferredColorScheme(.dark)
        .onAppear { camera.refreshAudioInputs() }
    }

    // MARK: - 偏好设置

    @ViewBuilder
    private var preferencesPage: some View {
        FormatSettingsCard(camera: camera)

        if camera.lensOptions.count > 1 {
            SettingsCard(title: "镜头") {
                ForEach(Array(camera.lensOptions.enumerated()), id: \.element.id) { index, lens in
                    if index > 0 { SettingsRowDivider() }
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

        SettingsCard(title: "通用") {
            SettingsRow(title: "方向锁定") {
                Picker("方向锁定", selection: Binding(
                    get: { camera.orientationLock },
                    set: { camera.setOrientationLock($0) }
                )) {
                    ForEach(CameraOrientationLock.allCases) { lock in
                        Text(lock.title).tag(lock)
                    }
                }
                .pickerStyle(.menu)
                .tint(.white)
            }
            SettingsRowDivider()
            SettingsRow(title: "镜像前置摄像头") {
                Toggle("", isOn: Binding(
                    get: { camera.mirrorFrontCamera },
                    set: { camera.setMirrorFrontCamera($0) }
                ))
                .labelsHidden()
                .tint(.yellow)
                .disabled(camera.isRecording)
            }
            SettingsRowDivider()
            SettingsRow(title: "时间码显示") {
                Picker("时间码显示", selection: Binding(
                    get: { camera.timecodeMode },
                    set: { camera.setTimecodeMode($0) }
                )) {
                    ForEach(CameraTimecodeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .tint(.white)
            }
        }

        SettingsCard(title: "帮助") {
            Link(destination: URL(string: "https://support.apple.com/guide/final-cut-camera/welcome/ios")!) {
                HStack {
                    Text("官方使用手册（参考）")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))
                }
                .frame(minHeight: 42)
                .contentShape(Rectangle())
            }
        }

        Text(recordingSettingsNote)
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.48))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 工具

    @ViewBuilder
    private var toolsPage: some View {
        SettingsCard(title: "构图") {
            SettingsRow(title: "网格叠层") {
                Toggle("", isOn: $camera.gridEnabled)
                    .labelsHidden()
                    .tint(.yellow)
            }
            SettingsRowDivider()
            SettingsRow(title: "水平仪") {
                Toggle("", isOn: $camera.levelEnabled)
                    .labelsHidden()
                    .tint(.yellow)
            }
            SettingsRowDivider()
            SettingsRow(title: "宽高比参考线") {
                Picker("宽高比参考线", selection: Binding(
                    get: { camera.aspectGuidesEnabled ? camera.selectedAspectRatio : "关闭" },
                    set: { ratio in
                        camera.selectedAspectRatio = ratio
                        camera.aspectGuidesEnabled = ratio != "关闭"
                    }
                )) {
                    Text("关闭").tag("关闭")
                    Text("正方形").tag("正方形")
                    Text("4:3").tag("4:3")
                    Text("16:9").tag("16:9")
                    Text("2.35:1").tag("2.35:1")
                }
                .pickerStyle(.menu)
                .tint(.white)
            }
            SettingsRowDivider()
            SettingsRow(title: "裁剪参考线") {
                Toggle("", isOn: $camera.cropEnabled)
                    .labelsHidden()
                    .tint(.yellow)
            }
        }

        SettingsCard(title: "曝光与对焦") {
            SettingsRow(title: "峰值对焦") {
                Toggle("", isOn: toolBinding(.peaking))
                    .labelsHidden()
                    .tint(.yellow)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("峰值灵敏度")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text("\(Int((camera.peakingSensitivity * 100).rounded()))")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.62))
                }
                Slider(
                    value: Binding(
                        get: { camera.peakingSensitivity },
                        set: { camera.setPeakingSensitivity($0) }
                    ),
                    in: 0...1
                )
                .tint(.yellow)
            }
            .padding(.vertical, 6)

            peakingColorSettingsRow

            exposureToolsLowerRows
        }

        Text("双指轻点取景画面可临时隐藏全部监视叠层，再次双指轻点恢复，开关状态保持不变。上滑信息卡、直方图或列示图可将其最小化，轻点小胶囊展开。")
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.48))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var peakingColorSettingsRow: some View {
        SettingsRow(title: "峰值颜色") {
            HStack(spacing: 12) {
                ForEach(CameraPeakingColor.allCases) { color in
                    Button {
                        camera.setPeakingColor(color)
                    } label: {
                        Circle()
                            .fill(color.swiftUIColor)
                            .frame(width: 26, height: 26)
                            .overlay {
                                Circle()
                                    .stroke(
                                        camera.peakingColor == color
                                            ? Color.white
                                            : Color.white.opacity(0.25),
                                        lineWidth: camera.peakingColor == color ? 2.5 : 1
                                    )
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("峰值颜色\(color.title)")
                    .accessibilityAddTraits(camera.peakingColor == color ? .isSelected : [])
                }
            }
        }
    }

    /// Zebra / false color / scopes / portrait meter rows of the
    /// 曝光与对焦 card. Extracted so the card's ViewBuilder stays
    /// within the type checker's budget.
    @ViewBuilder
    private var exposureToolsLowerRows: some View {
        SettingsRowDivider()
        SettingsRow(title: "过曝指示（斑马纹）") {
            Toggle("", isOn: toolBinding(.zebra))
                .labelsHidden()
                .tint(.yellow)
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("斑马阈值")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("\(Int((camera.zebraThreshold * 100).rounded())) IRE")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.62))
            }
            Slider(
                value: Binding(
                    get: { camera.zebraThreshold },
                    set: { camera.setZebraThreshold($0) }
                ),
                in: 0.70...1.0
            )
            .tint(.yellow)
        }
        .padding(.vertical, 6)

        SettingsRowDivider()
        SettingsRow(title: "假彩色") {
            Toggle("", isOn: toolBinding(.falseColor))
                .labelsHidden()
                .tint(.yellow)
        }
        scopeAndMeterRows
    }

    /// Histogram / parade / portrait meter rows. Split out of
    /// `exposureToolsLowerRows` so neither builder expression is
    /// large enough to risk a type-checker timeout.
    @ViewBuilder
    private var scopeAndMeterRows: some View {
        SettingsRowDivider()
        SettingsRow(title: "直方图") {
            Toggle("", isOn: toolBinding(.histogram))
                .labelsHidden()
                .tint(.yellow)
        }
        SettingsRowDivider()
        SettingsRow(title: "列示图") {
            Toggle("", isOn: toolBinding(.parade))
                .labelsHidden()
                .tint(.yellow)
        }
        SettingsRowDivider()
        SettingsRow(title: "竖屏音频表") {
            Toggle("", isOn: Binding(
                get: { camera.portraitAudioMeterEnabled },
                set: { camera.setPortraitAudioMeterEnabled($0) }
            ))
            .labelsHidden()
            .tint(.yellow)
        }
    }

    // MARK: - 音频

    @ViewBuilder
    private var audioPage: some View {
        SettingsCard(title: "音频输入") {
            SettingsRow(title: "输入源") {
                Picker("输入源", selection: Binding(
                    get: { camera.selectedAudioInputUID },
                    set: { camera.setAudioInput(uid: $0) }
                )) {
                    Text("自动").tag(String?.none)
                    ForEach(camera.audioInputs) { input in
                        Text(input.name).tag(String?.some(input.id))
                    }
                }
                .pickerStyle(.menu)
                .tint(.white)
                .disabled(camera.isRecording)
            }
            Text("当前输入：\(camera.currentAudioInputName)")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.48))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
        }

        SettingsCard(title: "电平") {
            VStack(alignment: .leading, spacing: 10) {
                audioMeterRow(label: "L", index: 0)
                audioMeterRow(label: "R", index: 1)
                Text(camera.isRecording || camera.portraitAudioMeterEnabled
                    ? "正在监测麦克风输入"
                    : "开始录制后显示实时电平，或在工具页打开竖屏音频表")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.48))
            }
            .padding(.vertical, 6)
        }
    }

    private func audioMeterRow(label: String, index: Int) -> some View {
        let level = camera.audioLevels.indices.contains(index) ? camera.audioLevels[index] : 0
        let peak = camera.audioPeaks.indices.contains(index) ? camera.audioPeaks[index] : 0
        return HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 14)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                    Capsule()
                        .fill(level > 0.88 ? Color.red : (level > 0.68 ? Color.yellow : Color.green))
                        .frame(width: max(3, geometry.size.width * level))
                    Rectangle()
                        .fill(.white.opacity(0.9))
                        .frame(width: 2, height: 12)
                        .offset(x: min(max(peak, 0), 1) * max(0, geometry.size.width - 2))
                }
            }
            .frame(height: 8)
        }
    }

    private func toolBinding(_ tool: MonitorTools) -> Binding<Bool> {
        Binding(
            get: { camera.monitorTools.contains(tool) },
            set: { camera.setMonitorTool(tool, enabled: $0) }
        )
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
}

/// Format quick panel opened by tapping the info card, like tapping
/// the recording details in Apple's app: codec / resolution / frame
/// rate / color space / stabilization, same state as settings.
struct FormatQuickSettingsView: View {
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
                Text("录制格式")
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
                FormatSettingsCard(camera: camera)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.035, green: 0.035, blue: 0.04))
        .preferredColorScheme(.dark)
    }
}

/// Shared format card: resolution / frame rate / codec / color space /
/// stabilization, limited to what the device and format support.
private struct FormatSettingsCard: View {
    @ObservedObject var camera: CameraSession

    var body: some View {
        SettingsCard(title: "拍摄格式") {
            SettingsRow(title: "分辨率") {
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

            SettingsRowDivider()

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

            SettingsRowDivider()
            SettingsRow(title: "编码") {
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
            SettingsRowDivider()
            SettingsRow(title: "色彩空间") {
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
            SettingsRowDivider()
            SettingsRow(title: "防抖") {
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
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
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
}

private struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .frame(height: 1)
    }
}

private struct SettingsRow<Value: View>: View {
    let title: String
    @ViewBuilder let value: () -> Value

    var body: some View {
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
