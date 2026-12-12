import SwiftUI

enum CameraControlSection: String, CaseIterable, Identifiable {
    case exposure
    case whiteBalance
    case focus
    case zoom
    case format

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: return "曝光"
        case .whiteBalance: return "白平衡"
        case .focus: return "对焦"
        case .zoom: return "变焦"
        case .format: return "格式"
        }
    }

    var symbol: String {
        switch self {
        case .exposure: return "sun.max"
        case .whiteBalance: return "camera.filters"
        case .focus: return "viewfinder"
        case .zoom: return "plus.magnifyingglass"
        case .format: return "video"
        }
    }
}

struct CameraControlsView: View {
    @ObservedObject var camera: CameraSession
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSection: CameraControlSection

    init(camera: CameraSession, initialSection: CameraControlSection = .exposure) {
        self.camera = camera
        _selectedSection = State(initialValue: initialSection)
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.white.opacity(0.32))
                .frame(width: 36, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 14)

            HStack {
                Text("调整")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { dismiss() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.yellow)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CameraControlSection.allCases) { section in
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) {
                                selectedSection = section
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: section.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(section.title)
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(selectedSection == section ? .black : .white.opacity(0.9))
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .background {
                                Capsule().fill(selectedSection == section ? Color.yellow : Color.white.opacity(0.09))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 18)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    sectionContent
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(red: 0.035, green: 0.035, blue: 0.04))
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .exposure:
            modePicker(
                title: "曝光模式",
                selection: Binding(
                    get: { camera.exposureMode },
                    set: { camera.setExposureMode($0) }
                )
            )
            if camera.exposureMode == .manual {
                ruler(
                    title: "ISO",
                    valueText: String(format: "%.0f", camera.iso),
                    value: Binding(get: { camera.iso }, set: { camera.setISO($0) }),
                    range: camera.minimumISO...max(camera.minimumISO + 1, camera.maximumISO),
                    step: 1
                )
                ruler(
                    title: "快门",
                    valueText: shutterLabel,
                    value: Binding(get: { camera.shutterSeconds }, set: { camera.setShutterDuration($0) }),
                    range: camera.minimumShutterSeconds...max(camera.minimumShutterSeconds + 0.0001, camera.maximumShutterSeconds)
                )
                Button {
                    camera.setShutterAngle180()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "angle")
                            .font(.system(size: 13, weight: .semibold))
                        Text("180° 快门（1/\(2 * max(camera.frameRate, 1))）")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(.yellow.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(.yellow.opacity(0.35), lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                helperText("自动曝光已启用。轻点取景画面可对主体进行对焦与测光。")
            }

        case .whiteBalance:
            modePicker(
                title: "白平衡",
                selection: Binding(
                    get: { camera.whiteBalanceMode },
                    set: { camera.setWhiteBalanceMode($0) }
                )
            )
            whiteBalancePresets
            if camera.whiteBalanceMode == .manual {
                ruler(
                    title: "色温",
                    valueText: String(format: "%.0f K", camera.whiteBalanceKelvin),
                    value: Binding(
                        get: { camera.whiteBalanceKelvin },
                        set: { camera.setWhiteBalance(temperature: $0, tint: camera.whiteBalanceTint) }
                    ),
                    range: 2000...10000,
                    step: 50
                )
                ruler(
                    title: "色调",
                    valueText: String(format: "%+.0f", camera.whiteBalanceTint),
                    value: Binding(
                        get: { camera.whiteBalanceTint },
                        set: { camera.setWhiteBalance(temperature: camera.whiteBalanceKelvin, tint: $0) }
                    ),
                    range: -150...150,
                    step: 1
                )
            } else {
                helperText("自动白平衡已启用。选择预置或切到手动可固定色温。")
            }

        case .focus:
            modePicker(
                title: "对焦模式",
                selection: Binding(
                    get: { camera.focusMode },
                    set: { camera.setFocusMode($0) }
                )
            )
            if camera.focusMode == .manual {
                ruler(
                    title: "镜头位置",
                    valueText: String(format: "%.2f", camera.focusPosition),
                    value: Binding(get: { camera.focusPosition }, set: { camera.setFocusPosition($0) }),
                    range: 0...1,
                    step: 0.01
                )
            } else {
                helperText("自动对焦已启用。轻点画面设置焦点；触摸并按住画面可锁定 AE/AF，再轻点解锁。")
            }

        case .zoom:
            ruler(
                title: "变焦",
                valueText: String(format: "%.2f×", camera.zoomFactor),
                value: Binding(get: { camera.zoomFactor }, set: { camera.setZoomFactor($0) }),
                range: 1...max(1.01, camera.maximumZoomFactor),
                step: 0.01
            )
            helperText("也可以在取景画面上使用双指手势进行连续变焦。")

        case .format:
            VStack(alignment: .leading, spacing: 12) {
                Text("视频格式")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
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

                Rectangle()
                    .fill(.white.opacity(0.1))
                    .frame(height: 1)

                Text("帧率")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                Picker("帧率", selection: Binding(
                    get: { camera.frameRate },
                    set: { camera.setFrameRate($0) }
                )) {
                    ForEach(camera.supportedFrameRates, id: \.self) { fps in
                        Text("\(fps) fps").tag(fps)
                    }
                }
                .pickerStyle(.segmented)
                .tint(.yellow)
                .disabled(camera.isRecording)

                Rectangle()
                    .fill(.white.opacity(0.1))
                    .frame(height: 1)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("编码")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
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
                    VStack(alignment: .leading, spacing: 5) {
                        Text("色彩空间")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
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
                    VStack(alignment: .leading, spacing: 5) {
                        Text("防抖")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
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
                    Spacer(minLength: 0)
                }
                helperText(camera.stabilization.cropsFrame
                    ? "电影防抖会裁切画面边缘。HDR 需要 HEVC 编码；这里只显示当前设备与格式实际支持的选项。"
                    : "这里只显示当前设备与格式实际支持的选项；HDR 需要 HEVC 编码。")
            }
            .padding(16)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func modePicker(
        title: String,
        selection: Binding<CameraExposureMode>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                Text("双击重置")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { camera.resetExposure() }
            Picker(title, selection: selection) {
                Text("自动").tag(CameraExposureMode.automatic)
                Text("手动").tag(CameraExposureMode.manual)
            }
            .pickerStyle(.segmented)
            .tint(.yellow)
        }
    }

    private func modePicker(
        title: String,
        selection: Binding<CameraWhiteBalanceMode>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                Text("双击重置")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { camera.resetWhiteBalance() }
            Picker(title, selection: selection) {
                Text("自动").tag(CameraWhiteBalanceMode.automatic)
                Text("手动").tag(CameraWhiteBalanceMode.manual)
            }
            .pickerStyle(.segmented)
            .tint(.yellow)
        }
    }

    private func modePicker(
        title: String,
        selection: Binding<CameraFocusMode>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                Text("双击重置")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { camera.resetFocus() }
            Picker(title, selection: selection) {
                Text("自动").tag(CameraFocusMode.automatic)
                Text("手动").tag(CameraFocusMode.manual)
            }
            .pickerStyle(.segmented)
            .tint(.yellow)
        }
    }

    private func ruler(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(valueText)
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.yellow)
                    .monospacedDigit()
            }
            GeometryReader { geometry in
                let fraction = min(max((value.wrappedValue - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.000001), 0), 1)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.13))
                        .frame(height: 2)
                        .padding(.horizontal, 3)

                    HStack(spacing: 0) {
                        ForEach(0..<31, id: \.self) { index in
                            Rectangle()
                                .fill(.white.opacity(index.isMultiple(of: 5) ? 0.52 : 0.23))
                                .frame(width: 1, height: index.isMultiple(of: 5) ? 13 : 7)
                            if index < 30 { Spacer(minLength: 0) }
                        }
                    }
                    .padding(.horizontal, 3)

                    Capsule()
                        .fill(.yellow)
                        .frame(width: 3, height: 30)
                        .offset(x: max(0, min(geometry.size.width - 3, fraction * (geometry.size.width - 3))))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let normalized = min(max(gesture.location.x / max(geometry.size.width, 1), 0), 1)
                            var next = range.lowerBound + normalized * (range.upperBound - range.lowerBound)
                            if let step {
                                next = (next / step).rounded() * step
                            }
                            value.wrappedValue = min(max(next, range.lowerBound), range.upperBound)
                        }
                )
            }
            .frame(height: 42)
        }
        .padding(15)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func helperText(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.48))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 3)
    }

    private var shutterLabel: String {
        let seconds = max(camera.shutterSeconds, 0.0001)
        let fraction = seconds < 1
            ? "1/\(Int((1 / seconds).rounded()))"
            : String(format: "%.2f 秒", seconds)
        let angle = Int((360 * seconds * Double(max(camera.frameRate, 1))).rounded())
        return "\(fraction) · \(angle)°"
    }

    private var whiteBalancePresets: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("预置")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    presetChip(title: "自动", symbol: "a.circle", isSelected: camera.whiteBalanceMode == .automatic) {
                        camera.setWhiteBalanceMode(.automatic)
                    }
                    ForEach(WhiteBalancePreset.all) { preset in
                        presetChip(
                            title: "\(preset.title) \(Int(preset.kelvin))K",
                            symbol: preset.symbol,
                            isSelected: camera.whiteBalanceMode == .manual
                                && abs(camera.whiteBalanceKelvin - preset.kelvin) < 60
                                && abs(camera.whiteBalanceTint) < 1
                        ) {
                            camera.applyWhiteBalancePreset(preset)
                        }
                    }
                }
            }
        }
    }

    private func presetChip(
        title: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? .black : .white.opacity(0.9))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background {
                Capsule().fill(isSelected ? Color.yellow : Color.white.opacity(0.09))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
