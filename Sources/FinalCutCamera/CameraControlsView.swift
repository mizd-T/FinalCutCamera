import SwiftUI

struct CameraControlsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var camera: CameraSession

    var body: some View {
        NavigationStack {
            Form {
                Section("录制格式") {
                    Picker("分辨率 / HDR", selection: Binding(
                        get: { camera.selectedFormatID },
                        set: { camera.setCaptureFormat($0) }
                    )) {
                        ForEach(camera.formatOptions) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    .disabled(camera.isRecording || camera.formatOptions.isEmpty)

                    Picker("帧率", selection: Binding(
                        get: { camera.frameRate },
                        set: { camera.setFrameRate($0) }
                    )) {
                        ForEach(camera.supportedFrameRates, id: \.self) { fps in
                            Text("\(fps) fps").tag(fps)
                        }
                    }
                    .disabled(camera.isRecording)

                    Text("格式与帧率均来自当前摄像头的实际能力。切换分辨率后，帧率会自动调整到新格式支持的值。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("曝光") {
                    Picker("曝光模式", selection: Binding(
                        get: { camera.exposureMode },
                        set: { camera.setExposureMode($0) }
                    )) {
                        ForEach(CameraExposureMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    valueRow("ISO", value: String(format: "%.0f", camera.iso))
                    Slider(
                        value: Binding(get: { camera.iso }, set: { camera.setISO($0) }),
                        in: camera.minimumISO...max(camera.minimumISO + 1, camera.maximumISO)
                    )
                    .disabled(camera.exposureMode != .manual)

                    valueRow("快门", value: shutterLabel)
                    Slider(
                        value: Binding(get: { camera.shutterSeconds }, set: { camera.setShutterDuration($0) }),
                        in: camera.minimumShutterSeconds...max(camera.minimumShutterSeconds + 0.0001, camera.maximumShutterSeconds)
                    )
                    .disabled(camera.exposureMode != .manual)
                }

                Section("白平衡") {
                    Picker("白平衡模式", selection: Binding(
                        get: { camera.whiteBalanceMode },
                        set: { camera.setWhiteBalanceMode($0) }
                    )) {
                        ForEach(CameraWhiteBalanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    valueRow("色温", value: String(format: "%.0f K", camera.whiteBalanceKelvin))
                    Slider(
                        value: Binding(get: { camera.whiteBalanceKelvin }, set: { camera.setWhiteBalanceKelvin($0) }),
                        in: 2000...10000,
                        step: 50
                    )
                    .disabled(camera.whiteBalanceMode != .manual)
                }

                Section("对焦与变焦") {
                    Picker("对焦模式", selection: Binding(
                        get: { camera.focusMode },
                        set: { camera.setFocusMode($0) }
                    )) {
                        ForEach(CameraFocusMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    valueRow("焦点位置", value: String(format: "%.2f", camera.focusPosition))
                    Slider(
                        value: Binding(get: { camera.focusPosition }, set: { camera.setFocusPosition($0) }),
                        in: 0...1
                    )
                    .disabled(camera.focusMode != .manual)

                    valueRow("变焦", value: String(format: "%.1f×", camera.zoomFactor))
                    Slider(
                        value: Binding(get: { camera.zoomFactor }, set: { camera.setZoomFactor($0) }),
                        in: 1...max(1.01, camera.maximumZoomFactor)
                    )
                }

                Section("设备状态") {
                    LabeledContent("摄像头", value: camera.deviceName)
                    LabeledContent("状态", value: camera.isRunning ? "运行中" : "未运行")
                    LabeledContent("录制", value: camera.isRecording ? "录制中" : "未录制")
                    Text(camera.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("拍摄控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func valueRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private var shutterLabel: String {
        let seconds = max(camera.shutterSeconds, 0.0001)
        return seconds < 1
            ? "1/\(Int((1 / seconds).rounded())) 秒"
            : String(format: "%.2f 秒", seconds)
    }
}
