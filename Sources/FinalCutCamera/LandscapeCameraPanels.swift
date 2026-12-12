import SwiftUI

struct LandscapeMonitorPanel: View {
    @Binding var page: Int
    @Binding var waveformEnabled: Bool
    @Binding var paradeEnabled: Bool
    @Binding var peakingEnabled: Bool
    @Binding var falseColorEnabled: Bool
    @Binding var zebraEnabled: Bool
    @Binding var cropEnabled: Bool
    @Binding var aspectGuidesEnabled: Bool
    @Binding var gridEnabled: Bool
    @Binding var levelEnabled: Bool
    @Binding var selectedAspectRatio: String
    @Binding var peakingColor: CameraPeakingColor
    @Binding var portraitAudioMeterEnabled: Bool
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 11) {
            HStack {
                Text("监视")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Scrollable so the extra rows (parade / peaking color /
            // audio meter) never clip on short landscape screens.
            ScrollView(showsIndicators: false) {
            VStack(spacing: 11) {
            if page == 0 {
                HStack(spacing: 9) {
                    monitorOption(
                        "直方图",
                        symbol: "chart.bar.xaxis",
                        isOn: $waveformEnabled
                    )
                    monitorOption(
                        "列示图",
                        symbol: "waveform.path.ecg",
                        isOn: $paradeEnabled
                    )
                }
                HStack(spacing: 9) {
                    monitorOption("峰值", symbol: "scope", isOn: $peakingEnabled)
                    monitorOption("假彩色", symbol: "circle.grid.3x3.fill", isOn: $falseColorEnabled)
                }
                HStack(spacing: 9) {
                    monitorOption("斑马纹", symbol: "line.3.horizontal", isOn: $zebraEnabled)
                    monitorOption("裁剪", symbol: "waveform.path", isOn: $cropEnabled)
                }
                peakingColorRow
            } else {
                Menu {
                    Button("关闭") {
                        selectedAspectRatio = "关闭"
                        aspectGuidesEnabled = false
                    }
                    Button("正方形") {
                        selectedAspectRatio = "正方形"
                        aspectGuidesEnabled = true
                    }
                    Button("4:3") {
                        selectedAspectRatio = "4:3"
                        aspectGuidesEnabled = true
                    }
                    Button("16:9") {
                        selectedAspectRatio = "16:9"
                        aspectGuidesEnabled = true
                    }
                    Button("2.35:1") {
                        selectedAspectRatio = "2.35:1"
                        aspectGuidesEnabled = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(aspectGuidesEnabled ? .black : .white.opacity(0.76))
                            .frame(width: 36, height: 36)
                            .background(aspectGuidesEnabled ? Color.yellow : Color.white.opacity(0.075), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("宽高比参考线")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                            Text(selectedAspectRatio == "关闭" ? "关闭" : selectedAspectRatio)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.52))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 58)
                    .background(.white.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
                monitorOption(
                    "网格叠层",
                    symbol: "grid",
                    isOn: $gridEnabled
                )
                monitorOption(
                    "水平仪",
                    symbol: "level",
                    isOn: $levelEnabled
                )
                monitorOption(
                    "竖屏音频表",
                    symbol: "waveform",
                    isOn: $portraitAudioMeterEnabled
                )
            }

            }
            }

            HStack(spacing: 7) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { page = 0 }
                } label: {
                    Circle()
                        .fill(page == 0 ? .white.opacity(0.85) : .white.opacity(0.28))
                        .frame(width: 7, height: 7)
                        .padding(4)
                }
                .buttonStyle(.plain)
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { page = 1 }
                } label: {
                    Circle()
                        .fill(page == 1 ? .white.opacity(0.85) : .white.opacity(0.28))
                        .frame(width: 7, height: 7)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 1)
        }
        .padding(15)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(Color(red: 0.13, green: 0.105, blue: 0.105).opacity(0.78))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .stroke(.white.opacity(0.08), lineWidth: 1)
                }
        }
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { gesture in
                    if gesture.translation.width < -28 {
                        withAnimation(.easeOut(duration: 0.18)) { page = 1 }
                    } else if gesture.translation.width > 28 {
                        withAnimation(.easeOut(duration: 0.18)) { page = 0 }
                    }
                }
        )
        .preferredColorScheme(.dark)
    }

    /// Peak outline color picker: 荧光绿 / 红 / 黄 / 白.
    private var peakingColorRow: some View {
        HStack(spacing: 10) {
            Text("峰值颜色")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 0)
            ForEach(CameraPeakingColor.allCases) { color in
                Button {
                    peakingColor = color
                } label: {
                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 24, height: 24)
                        .overlay {
                            Circle()
                                .stroke(
                                    peakingColor == color ? Color.white : Color.white.opacity(0.25),
                                    lineWidth: peakingColor == color ? 2.5 : 1
                                )
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("峰值颜色\(color.title)")
                .accessibilityAddTraits(peakingColor == color ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 48)
        .background(.white.opacity(0.055), in: Capsule())
    }

    private func monitorOption(
        _ title: String,
        symbol: String,
        isOn: Binding<Bool>
    ) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isOn.wrappedValue ? .black : .white.opacity(0.76))
                    .frame(width: 36, height: 36)
                    .background(isOn.wrappedValue ? Color.yellow : Color.white.opacity(0.075), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(isOn.wrappedValue ? "打开" : "关闭")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.white.opacity(0.52))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 58)
            .background(.white.opacity(0.055), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct LandscapeControlsPanel: View {
    @ObservedObject var camera: CameraSession
    @Binding var selectedSection: CameraControlSection
    let onClose: () -> Void

    @State private var showModeMenu = false
    @State private var showLensMenu = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 8) {
                Capsule()
                    .fill(.white.opacity(0.3))
                    .frame(width: 43, height: 5)
                    .padding(.top, 1)

                HStack(spacing: 8) {
                    Button {
                        if hasAutomaticMode {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showModeMenu.toggle()
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isAutomatic ? "a.circle" : "m.circle")
                                .font(.system(size: 14, weight: .medium))
                            Text(modeTitle)
                                .font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .opacity(hasAutomaticMode ? 0.7 : 0)
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(.white.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasAutomaticMode)

                    Spacer(minLength: 0)

                    Button {
                        selectedSection = .format
                        showModeMenu = false
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                controlContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 0) {
                    controlTab(.whiteBalance, symbol: "camera.filters", title: "白平衡")
                    controlTab(.exposure, symbol: "camera.aperture", title: "曝光")
                    controlTab(.focus, symbol: "viewfinder", title: "对焦")
                    controlTab(.zoom, symbol: "plus.magnifyingglass", title: "缩放")
                }
                .frame(height: 42)
            }
            .padding(.horizontal, 13)
            .padding(.bottom, 9)

            if showModeMenu && hasAutomaticMode {
                VStack(alignment: .leading, spacing: 0) {
                    modeChoice(isAuto: true)
                    modeChoice(isAuto: false)
                    if selectedSection == .whiteBalance {
                        Divider().overlay(.white.opacity(0.12)).padding(.vertical, 7)
                        Text("预置")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.42))
                            .padding(.horizontal, 12)
                            .padding(.bottom, 3)
                        ForEach(WhiteBalancePreset.all) { preset in
                            whiteBalancePreset(preset)
                        }
                    }
                }
                .padding(7)
                .frame(width: selectedSection == .whiteBalance ? 230 : 150)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color(red: 0.16, green: 0.14, blue: 0.14).opacity(0.88))
                        }
                }
                .offset(x: selectedSection == .whiteBalance ? -220 : 8, y: 45)
                .zIndex(3)
            }

            if showLensMenu && selectedSection == .zoom {
                VStack(spacing: 0) {
                    ForEach(camera.lensOptions) { lens in
                        Button {
                            camera.switchRearLens(lens.id)
                            withAnimation(.easeOut(duration: 0.16)) { showLensMenu = false }
                        } label: {
                            HStack {
                                Text(lensDisplayTitle(lens))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                if camera.selectedLensID == lens.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                }
                            }
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .frame(width: 170)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color(red: 0.16, green: 0.14, blue: 0.14).opacity(0.90))
                        }
                }
                .offset(x: -170, y: 82)
                .zIndex(4)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(Color(red: 0.105, green: 0.09, blue: 0.09).opacity(0.87))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .stroke(.white.opacity(0.08), lineWidth: 1)
                }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var controlContent: some View {
        switch selectedSection {
        case .exposure:
            if camera.exposureMode == .manual {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        LandscapeValueDial(
                            title: "快门",
                            valueText: shutterLabel,
                            value: Binding(get: { camera.shutterSeconds }, set: { camera.setShutterDuration($0) }),
                            range: camera.minimumShutterSeconds...max(camera.minimumShutterSeconds + 0.0001, camera.maximumShutterSeconds),
                            onDoubleTapTitle: { camera.resetExposure() }
                        )
                        LandscapeValueDial(
                            title: "ISO",
                            valueText: String(format: "%.0f", camera.iso),
                            value: Binding(get: { camera.iso }, set: { camera.setISO($0) }),
                            range: camera.minimumISO...max(camera.minimumISO + 1, camera.maximumISO),
                            step: 1,
                            onDoubleTapTitle: { camera.resetExposure() }
                        )
                    }
                    Button {
                        camera.setShutterAngle180()
                    } label: {
                        Text("180° 快门（1/\(2 * max(camera.frameRate, 1))）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.yellow)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(.yellow.opacity(0.14), in: Capsule())
                            .overlay(Capsule().stroke(.yellow.opacity(0.35), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LandscapeValueDial(
                    title: "EV 补偿",
                    valueText: String(format: "%+.1f", camera.exposureTargetBias),
                    value: Binding(get: { camera.exposureTargetBias }, set: { camera.setExposureTargetBias($0) }),
                    range: camera.minimumExposureTargetBias...max(camera.minimumExposureTargetBias + 0.1, camera.maximumExposureTargetBias),
                    step: 0.1
                )
            }

        case .whiteBalance:
            if camera.whiteBalanceMode == .manual {
                HStack(spacing: 8) {
                    LandscapeValueDial(
                        title: "色温",
                        valueText: String(format: "%.0f K", camera.whiteBalanceKelvin),
                        value: Binding(
                            get: { camera.whiteBalanceKelvin },
                            set: { camera.setWhiteBalance(temperature: $0, tint: camera.whiteBalanceTint) }
                        ),
                        range: 2000...10000,
                        step: 50,
                        onDoubleTapTitle: { camera.resetWhiteBalance() }
                    )
                    LandscapeValueDial(
                        title: "色调",
                        valueText: String(format: "%+.0f", camera.whiteBalanceTint),
                        value: Binding(
                            get: { camera.whiteBalanceTint },
                            set: { camera.setWhiteBalance(temperature: camera.whiteBalanceKelvin, tint: $0) }
                        ),
                        range: -150...150,
                        step: 1,
                        onDoubleTapTitle: { camera.resetWhiteBalance() }
                    )
                }
            } else {
                autoSummary(title: "自动白平衡", value: String(format: "%.0f K", camera.whiteBalanceKelvin))
            }

        case .focus:
            if camera.focusMode == .manual {
                LandscapeValueDial(
                    title: "对焦",
                    valueText: String(format: "%.2f", camera.focusPosition),
                    value: Binding(get: { camera.focusPosition }, set: { camera.setFocusPosition($0) }),
                    range: 0...1,
                    step: 0.01,
                    onDoubleTapTitle: { camera.resetFocus() }
                )
            } else {
                autoSummary(title: "自动对焦", value: "轻点取景画面选择焦点")
            }

        case .zoom:
            VStack(spacing: 6) {
                HStack {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { showLensMenu.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Text("镜头 · \(selectedLensTitle)")
                                .font(.system(size: 11, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(.white.opacity(0.68))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(String(format: "%.1f×", camera.zoomFactor))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.76))
                }
                LandscapeValueDial(
                    title: "平滑缩放",
                    valueText: String(format: "%.2f×", camera.zoomFactor),
                    value: Binding(get: { camera.zoomFactor }, set: { camera.setZoomFactor($0) }),
                    range: 1...max(1.01, camera.maximumZoomFactor),
                    step: 0.01
                )
            }

        case .format:
            ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("分辨率")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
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
                VStack(alignment: .leading, spacing: 5) {
                    Text("帧率")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                    Picker("帧率", selection: Binding(
                        get: { camera.frameRate },
                        set: { camera.setFrameRate($0) }
                    )) {
                        ForEach(camera.supportedFrameRates, id: \.self) { fps in
                            Text("\(fps) fps").tag(fps)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(.white)
                    .disabled(camera.isRecording)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("编码")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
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
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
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
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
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
            if camera.stabilization.cropsFrame {
                Text("电影防抖会裁切画面边缘。")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.48))
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("方向锁定")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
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
                VStack(alignment: .leading, spacing: 5) {
                    Text("音频输入")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                    Picker("音频输入", selection: Binding(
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
                VStack(alignment: .leading, spacing: 5) {
                    Text("镜像前置")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                    Toggle("", isOn: Binding(
                        get: { camera.mirrorFrontCamera },
                        set: { camera.setMirrorFrontCamera($0) }
                    ))
                    .labelsHidden()
                    .tint(.yellow)
                    .disabled(camera.isRecording)
                }
                Spacer(minLength: 0)
            }
            Text("当前音频输入：\(camera.currentAudioInputName)")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.48))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .onAppear { camera.refreshAudioInputs() }
        }
    }

    private func controlTab(_ section: CameraControlSection, symbol: String, title: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                selectedSection = section
                showModeMenu = false
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: selectedSection == section ? .semibold : .regular))
                Capsule()
                    .fill(selectedSection == section ? Color.yellow : Color.clear)
                    .frame(width: 16, height: 2)
            }
            .foregroundStyle(selectedSection == section ? .white : .white.opacity(0.48))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func modeChoice(isAuto: Bool) -> some View {
        Button {
            setAutomatic(isAuto)
            withAnimation(.easeOut(duration: 0.16)) {
                showModeMenu = false
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: isAuto ? "a.circle" : "m.circle")
                    .font(.system(size: 14, weight: .medium))
                Text(isAuto ? "自动" : "手动")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                if isAutomatic == isAuto {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func whiteBalancePreset(_ preset: WhiteBalancePreset) -> some View {
        Button {
            camera.applyWhiteBalancePreset(preset)
            withAnimation(.easeOut(duration: 0.16)) {
                showModeMenu = false
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                Text("\(preset.title)（\(Int(preset.kelvin))K）")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                if camera.whiteBalanceMode == .manual && abs(camera.whiteBalanceKelvin - preset.kelvin) < 60 {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func lensDisplayTitle(_ lens: CameraLensOption) -> String {
        switch lens.id {
        case "ultraWide": return "13 毫米"
        case "wide": return "26 毫米"
        case "telephoto": return "52 毫米"
        default: return lens.title
        }
    }

    private func autoSummary(title: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "a.circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.07), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Text(value)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.54))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var hasAutomaticMode: Bool {
        selectedSection == .exposure || selectedSection == .whiteBalance || selectedSection == .focus
    }

    private var isAutomatic: Bool {
        switch selectedSection {
        case .exposure: return camera.exposureMode == .automatic
        case .whiteBalance: return camera.whiteBalanceMode == .automatic
        case .focus: return camera.focusMode == .automatic
        case .zoom, .format: return false
        }
    }

    private var modeTitle: String {
        if selectedSection == .zoom { return "平滑缩放" }
        if selectedSection == .format { return "视频格式" }
        return isAutomatic ? "自动" : "手动"
    }

    private var selectedLensTitle: String {
        camera.lensOptions.first(where: { $0.id == camera.selectedLensID })?.title ?? "当前镜头"
    }

    private var shutterLabel: String {
        let seconds = max(camera.shutterSeconds, 0.0001)
        return seconds < 1
            ? "1/\(Int((1 / seconds).rounded()))"
            : String(format: "%.2f 秒", seconds)
    }

    private func setAutomatic(_ automatic: Bool) {
        switch selectedSection {
        case .exposure:
            camera.setExposureMode(automatic ? .automatic : .manual)
        case .whiteBalance:
            camera.setWhiteBalanceMode(automatic ? .automatic : .manual)
        case .focus:
            camera.setFocusMode(automatic ? .automatic : .manual)
        case .zoom, .format:
            break
        }
    }
}

private struct LandscapeValueDial: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var onDoubleTapTitle: (() -> Void)? = nil

    @State private var dragValue: Double?

    private var fraction: Double {
        let displayedValue = dragValue ?? value
        return min(max((displayedValue - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.000001), 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.67))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { onDoubleTapTitle?() }
                Spacer(minLength: 3)
                Text(valueText)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.yellow)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            GeometryReader { geometry in
                ZStack {
                    HStack(spacing: 7) {
                        ForEach(0..<25, id: \.self) { index in
                            Capsule()
                                .fill(.white.opacity(index.isMultiple(of: 5) ? 0.58 : 0.25))
                                .frame(width: 1, height: index.isMultiple(of: 5) ? 20 : 10)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 3)

                    Capsule()
                        .fill(.yellow)
                        .frame(width: 2, height: 30)
                        .offset(x: (fraction - 0.5) * max(0, geometry.size.width - 4))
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
                            next = min(max(next, range.lowerBound), range.upperBound)

                            // Track the finger locally. Do not enqueue hardware work
                            // while the gesture is active; apply one final value on release.
                            dragValue = next
                        }
                        .onEnded { _ in
                            // Always apply the exact final value when the user releases.
                            if let finalValue = dragValue {
                                value = finalValue
                            }
                            dragValue = nil
                        }
                )
            }
            .frame(height: 36)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}
