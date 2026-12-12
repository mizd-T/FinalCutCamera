import AVFoundation
import CoreImage
import Metal
import QuartzCore
import SwiftUI

/// Monitor assists that need live frame analysis. Grid / level / crop /
/// aspect guides are pure SwiftUI overlays and do not live here.
struct MonitorTools: OptionSet {
    let rawValue: Int

    static let peaking = MonitorTools(rawValue: 1 << 0)
    static let zebra = MonitorTools(rawValue: 1 << 1)
    static let falseColor = MonitorTools(rawValue: 1 << 2)
    static let histogram = MonitorTools(rawValue: 1 << 3)
    static let parade = MonitorTools(rawValue: 1 << 4)

    /// Tools that draw into the full-frame overlay image.
    var needsOverlayImage: Bool {
        !intersection([.peaking, .zebra, .falseColor]).isEmpty
    }
}

/// Normalized histogram bins (0...1), computed from downscaled frames.
struct HistogramData {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
    var luma: [Float]
}

/// RGB parade traces: per-column peak (0...1) for each channel,
/// left-to-right across the frame, like Apple's RGB parade.
struct ParadeData {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
}

/// Focus-peaking outline color, selectable like Apple's peaking
/// color setting. Lime green is Apple's default.
enum CameraPeakingColor: String, CaseIterable, Identifiable {
    case green
    case red
    case yellow
    case white

    var id: String { rawValue }

    var title: String {
        switch self {
        case .green: return "荧光绿"
        case .red: return "红"
        case .yellow: return "黄"
        case .white: return "白"
        }
    }

    /// Components fed to the monitor kernel.
    var rgb: (red: Float, green: Float, blue: Float) {
        switch self {
        case .green: return (0.45, 1.0, 0.10)
        case .red: return (1.0, 0.15, 0.15)
        case .yellow: return (1.0, 0.85, 0.10)
        case .white: return (1.0, 1.0, 1.0)
        }
    }

    var swiftUIColor: Color {
        let components = rgb
        return Color(
            red: Double(components.red),
            green: Double(components.green),
            blue: Double(components.blue)
        )
    }
}

/// Holds the latest processed overlay / histogram for SwiftUI.
///
/// Kept separate from `CameraSession` so the ~20 fps overlay updates only
/// invalidate the small overlay views, not the whole camera layout.
final class MonitorOverlayModel: ObservableObject {
    @Published var overlayImage: CGImage?
    @Published var histogram: HistogramData?
    @Published var parade: ParadeData?
}

/// Receives frames from `AVCaptureVideoDataOutput` and renders the monitor
/// overlay (focus peaking / zebra / false color) plus histogram data.
///
/// Performance safeguards for older phones (iPhone 12 mini class):
/// - The data output connection is disabled entirely while no tool is on,
///   so this delegate is never called in normal shooting.
/// - Frames are downscaled to at most 720 px on the long edge before any
///   processing, and processing is throttled to ~20 fps (histogram ~10 fps).
/// - One CIKernel pass computes peaking + zebra + false color together.
/// - `alwaysDiscardsLateVideoFrames` is set on the output, so a slow frame
///   drops the next one instead of building up latency.
final class MonitorFrameProcessor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let model: MonitorOverlayModel
    private let context: CIContext
    private let kernel: CIKernel?

    private let lock = NSLock()
    private var tools: MonitorTools = []
    /// Edge threshold derived from sensitivity; lower = more peaking.
    private var peakingThreshold: Float = 0.09
    private var zebraThreshold: Float = 0.95
    private var peakingColor: (red: Float, green: Float, blue: Float) = (0.45, 1.0, 0.10)

    // Video-queue confined state.
    private var lastOverlayTime: TimeInterval = 0
    private var lastScopeTime: TimeInterval = 0
    private var zebraPhase: Float = 0
    private var scopeBuffer: [UInt8] = []

    init(model: MonitorOverlayModel) {
        self.model = model
        if let device = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: device, options: [
                .cacheIntermediates: false,
                .workingColorSpace: CGColorSpaceCreateDeviceRGB()
            ])
        } else {
            context = CIContext(options: [.cacheIntermediates: false])
        }
        kernel = CIKernel(source: Self.kernelSource)
        super.init()
    }

    func setTools(_ tools: MonitorTools) {
        lock.lock()
        self.tools = tools
        lock.unlock()

        if tools.isEmpty {
            DispatchQueue.main.async { [model] in
                model.overlayImage = nil
                model.histogram = nil
                model.parade = nil
            }
        } else {
            let clearOverlay = !tools.needsOverlayImage
            let clearHistogram = !tools.contains(.histogram)
            let clearParade = !tools.contains(.parade)
            if clearOverlay || clearHistogram || clearParade {
                DispatchQueue.main.async { [model] in
                    if clearOverlay { model.overlayImage = nil }
                    if clearHistogram { model.histogram = nil }
                    if clearParade { model.parade = nil }
                }
            }
        }
    }

    /// Sensitivity 0...1 maps to an edge threshold of 0.20...0.03;
    /// the 0.65 default reproduces the original fixed 0.09 threshold.
    func setPeakingSensitivity(_ sensitivity: Double) {
        lock.lock()
        peakingThreshold = Float(0.20 - min(max(sensitivity, 0), 1) * 0.17)
        lock.unlock()
    }

    func setZebraThreshold(_ threshold: Double) {
        lock.lock()
        zebraThreshold = Float(min(max(threshold, 0.70), 1))
        lock.unlock()
    }

    func setPeakingColor(_ color: CameraPeakingColor) {
        lock.lock()
        peakingColor = color.rgb
        lock.unlock()
    }

    private func currentTools() -> MonitorTools {
        lock.lock()
        defer { lock.unlock() }
        return tools
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let tools = currentTools()
        guard !tools.isEmpty,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CACurrentMediaTime()
        let wantsOverlay = tools.needsOverlayImage && now - lastOverlayTime >= 1.0 / 20.0
        let wantsScopes = !tools.intersection([.histogram, .parade]).isEmpty
            && now - lastScopeTime >= 1.0 / 10.0
        guard wantsOverlay || wantsScopes else { return }

        let frame = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = frame.extent
        guard extent.width > 0, extent.height > 0 else { return }

        if wantsOverlay {
            lastOverlayTime = now
            zebraPhase += 0.04
            renderOverlay(frame: frame, extent: extent, tools: tools)
        }
        if wantsScopes {
            lastScopeTime = now
            computeScopes(frame: frame, extent: extent, tools: tools)
        }
    }

    private func renderOverlay(frame: CIImage, extent: CGRect, tools: MonitorTools) {
        guard let kernel else { return }

        // Downscale before the kernel: peaking/zebra read fine at 720 px and
        // the GPU cost stays small even when recording 4K.
        let longEdge = max(extent.width, extent.height)
        let scale = longEdge > 720 ? 720 / longEdge : 1
        let scaled = scale < 1
            ? frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : frame

        lock.lock()
        let peakingThreshold = self.peakingThreshold
        let zebraThreshold = self.zebraThreshold
        let peakingColor = self.peakingColor
        lock.unlock()

        let kernelArguments: [Any] = [
            scaled,
            Float(tools.contains(.peaking) ? 1 : 0),
            Float(tools.contains(.zebra) ? 1 : 0),
            Float(tools.contains(.falseColor) ? 1 : 0),
            zebraPhase,
            peakingThreshold,
            zebraThreshold,
            CIVector(
                x: CGFloat(peakingColor.red),
                y: CGFloat(peakingColor.green),
                z: CGFloat(peakingColor.blue)
            )
        ]
        guard let output = kernel.apply(
            extent: scaled.extent,
            roiCallback: { _, rect in rect.insetBy(dx: -4, dy: -4) },
            arguments: kernelArguments
        ) else { return }

        guard let cgImage = context.createCGImage(
            output,
            from: output.extent,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        ) else { return }

        DispatchQueue.main.async { [model] in
            // The user may have switched everything off while this frame was
            // being processed; don't resurrect a stale overlay.
            if self.currentTools().needsOverlayImage {
                model.overlayImage = cgImage
            }
        }
    }

    /// Histogram + RGB parade share one downscaled bitmap render
    /// (~10 fps): histogram bins every pixel, parade keeps the peak
    /// R/G/B per column group across the frame width.
    private func computeScopes(frame: CIImage, extent: CGRect, tools: MonitorTools) {
        // 192 wide = 96 parade columns of 2 px each; histogram bins are
        // unaffected by the slightly larger sample.
        let targetWidth = 192
        let scale = CGFloat(targetWidth) / extent.width
        let targetHeight = max(1, Int((extent.height * scale).rounded()))
        let scaled = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let byteCount = targetWidth * targetHeight * 4
        if scopeBuffer.count != byteCount {
            scopeBuffer = [UInt8](repeating: 0, count: byteCount)
        }
        scopeBuffer.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            context.render(
                scaled,
                toBitmap: baseAddress,
                rowBytes: targetWidth * 4,
                bounds: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
        }

        let wantsHistogram = tools.contains(.histogram)
        let wantsParade = tools.contains(.parade)
        let binCount = 64
        let columnCount = 96
        var red = [Float](repeating: 0, count: binCount)
        var green = [Float](repeating: 0, count: binCount)
        var blue = [Float](repeating: 0, count: binCount)
        var luma = [Float](repeating: 0, count: binCount)
        var paradeRed = [Float](repeating: 0, count: columnCount)
        var paradeGreen = [Float](repeating: 0, count: columnCount)
        var paradeBlue = [Float](repeating: 0, count: columnCount)

        // Cap sampled rows so portrait frames stay cheap at 10 fps.
        let rowStride = max(1, targetHeight / 160)
        var row = 0
        while row < targetHeight {
            var column = 0
            while column < targetWidth {
                let index = (row * targetWidth + column) * 4
                guard index + 3 < scopeBuffer.count else { break }
                let r = scopeBuffer[index]
                let g = scopeBuffer[index + 1]
                let b = scopeBuffer[index + 2]
                if wantsHistogram {
                    red[Int(r) * binCount / 256] += 1
                    green[Int(g) * binCount / 256] += 1
                    blue[Int(b) * binCount / 256] += 1
                    let y = (Int(r) * 54 + Int(g) * 182 + Int(b) * 19) / 255
                    luma[min(y * binCount / 256, binCount - 1)] += 1
                }
                if wantsParade {
                    let bucket = min(column * columnCount / targetWidth, columnCount - 1)
                    paradeRed[bucket] = max(paradeRed[bucket], Float(r) / 255)
                    paradeGreen[bucket] = max(paradeGreen[bucket], Float(g) / 255)
                    paradeBlue[bucket] = max(paradeBlue[bucket], Float(b) / 255)
                }
                column += 1
            }
            row += rowStride
        }

        func normalized(_ bins: [Float]) -> [Float] {
            // Ignore the extreme bins when scaling so a large clipped area
            // does not flatten the rest of the graph.
            let peak = bins.dropFirst().dropLast().max() ?? 1
            guard peak > 0 else { return bins }
            return bins.map { min($0 / peak, 1) }
        }

        let histogramData = wantsHistogram ? HistogramData(
            red: normalized(red),
            green: normalized(green),
            blue: normalized(blue),
            luma: normalized(luma)
        ) : nil
        let paradeData = wantsParade ? ParadeData(
            red: paradeRed,
            green: paradeGreen,
            blue: paradeBlue
        ) : nil
        DispatchQueue.main.async { [model] in
            let current = self.currentTools()
            if let histogramData, current.contains(.histogram) {
                model.histogram = histogramData
            }
            if let paradeData, current.contains(.parade) {
                model.parade = paradeData
            }
        }
    }

    // One kernel pass for peaking + zebra + false color. Output is
    // transparent where nothing is drawn, so it composites over the live
    // preview; false color paints an opaque replacement image.
    private static let kernelSource = """
    float monitorLuma(vec3 c) {
        return dot(c, vec3(0.2126, 0.7152, 0.0722));
    }

    vec3 falseColorPalette(float l) {
        vec3 c = vec3(0.0, 0.0, 0.0);
        c = mix(c, vec3(0.35, 0.0, 0.55), smoothstep(0.02, 0.12, l));
        c = mix(c, vec3(0.0, 0.15, 0.85), smoothstep(0.12, 0.28, l));
        c = mix(c, vec3(0.0, 0.75, 0.85), smoothstep(0.28, 0.42, l));
        c = mix(c, vec3(0.10, 0.80, 0.25), smoothstep(0.42, 0.55, l));
        c = mix(c, vec3(0.95, 0.85, 0.10), smoothstep(0.55, 0.70, l));
        c = mix(c, vec3(0.98, 0.45, 0.05), smoothstep(0.70, 0.85, l));
        c = mix(c, vec3(0.90, 0.05, 0.10), smoothstep(0.85, 0.95, l));
        c = mix(c, vec3(1.0, 0.75, 0.85), smoothstep(0.95, 0.99, l));
        c = mix(c, vec3(1.0, 1.0, 1.0), smoothstep(0.99, 1.0, l));
        return c;
    }

    kernel vec4 monitorTools(sampler src, float peaking, float zebra, float falseColor, float phase, float peakingThreshold, float zebraThreshold, vec3 peakingColor) {
        vec2 coord = samplerCoord(src);
        vec4 color = sample(src, coord);
        float luma = monitorLuma(color.rgb);
        vec4 result = vec4(0.0, 0.0, 0.0, 0.0);

        if (falseColor > 0.5) {
            result = vec4(falseColorPalette(luma), 1.0);
        }

        if (zebra > 0.5 && luma > zebraThreshold) {
            // Apple-style overexposure warning: red diagonal hash stripes
            // over clipped highlights, transparent between stripes so the
            // underlying image still shows through.
            float stripe = step(0.5, fract((destCoord().x + destCoord().y) / 16.0 + phase));
            if (stripe > 0.5) {
                result = vec4(1.0, 0.08, 0.08, 1.0);
            }
        }

        if (peaking > 0.5) {
            float edge = 0.0;
            edge = max(edge, abs(luma - monitorLuma(sample(src, coord + vec2(2.0, 0.0)).rgb)));
            edge = max(edge, abs(luma - monitorLuma(sample(src, coord + vec2(-2.0, 0.0)).rgb)));
            edge = max(edge, abs(luma - monitorLuma(sample(src, coord + vec2(0.0, 2.0)).rgb)));
            edge = max(edge, abs(luma - monitorLuma(sample(src, coord + vec2(0.0, -2.0)).rgb)));
            if (edge > peakingThreshold) {
                // Focus peaking outline in the user-selected color
                // (lime green by default, like Apple's app).
                result = vec4(peakingColor, 1.0);
            }
        }

        return result;
    }
    """
}

/// Full-frame monitor overlay (peaking / zebra / false color), drawn above
/// the preview layer. Crops exactly like the preview's resizeAspectFill.
struct MonitorOverlayView: View {
    @ObservedObject var model: MonitorOverlayModel

    var body: some View {
        GeometryReader { geometry in
            if let image = model.overlayImage {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            }
        }
        .allowsHitTesting(false)
    }
}

/// Shared dark card behind the scope overlays (histogram / parade).
struct MonitorCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.black.opacity(0.47))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(.white.opacity(0.10), lineWidth: 1)
                }
        }
    }
}

extension View {
    func monitorCardBackground() -> some View {
        modifier(MonitorCardBackground())
    }
}

/// Small pill a monitor card collapses into when swiped away
/// (Apple 2.4 swipe-to-minimize overlays); tap to expand again.
struct MinimizedOverlayPill: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color(white: 0.16).opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，轻点展开")
    }
}

/// RGB parade: three side-by-side panels tracing each channel's peak
/// level per frame column, like Apple's RGB parade monitor.
struct ParadeView: View {
    @ObservedObject var model: MonitorOverlayModel

    var body: some View {
        Canvas { context, size in
            let plot = CGRect(
                x: 6,
                y: 6,
                width: max(size.width - 12, 1),
                height: max(size.height - 12, 1)
            )
            let panelWidth = plot.width / 3

            for fraction in [CGFloat(0.25), 0.5, 0.75] {
                var line = Path()
                line.move(to: CGPoint(x: plot.minX, y: plot.minY + plot.height * fraction))
                line.addLine(to: CGPoint(x: plot.maxX, y: plot.minY + plot.height * fraction))
                context.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: 0.7)
            }
            for divider in [CGFloat(1), 2] {
                var line = Path()
                line.move(to: CGPoint(x: plot.minX + panelWidth * divider, y: plot.minY))
                line.addLine(to: CGPoint(x: plot.minX + panelWidth * divider, y: plot.maxY))
                context.stroke(line, with: .color(.white.opacity(0.18)), lineWidth: 0.8)
            }

            guard let data = model.parade else { return }

            func trace(_ values: [Float], panel: Int, color: Color) {
                guard values.count > 1 else { return }
                let panelX = plot.minX + panelWidth * CGFloat(panel)
                var path = Path()
                path.move(to: CGPoint(x: panelX, y: plot.maxY))
                for (index, value) in values.enumerated() {
                    let x = panelX + panelWidth * CGFloat(index) / CGFloat(values.count - 1)
                    let y = plot.maxY - plot.height * CGFloat(min(max(value, 0), 1))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: panelX + panelWidth, y: plot.maxY))
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(0.55)))
                context.stroke(path, with: .color(color.opacity(0.95)), lineWidth: 1)
            }

            trace(data.red, panel: 0, color: .red)
            trace(data.green, panel: 1, color: .green)
            trace(data.blue, panel: 2, color: .blue)
        }
        .monitorCardBackground()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RGB 列示图")
    }
}

/// Small live RGB + luma histogram, styled like the other monitor cards.
struct HistogramView: View {
    @ObservedObject var model: MonitorOverlayModel

    var body: some View {
        Canvas { context, size in
            let plot = CGRect(
                x: 6,
                y: 6,
                width: max(size.width - 12, 1),
                height: max(size.height - 12, 1)
            )

            for fraction in [CGFloat(0.25), 0.5, 0.75] {
                var line = Path()
                line.move(to: CGPoint(x: plot.minX + plot.width * fraction, y: plot.minY))
                line.addLine(to: CGPoint(x: plot.minX + plot.width * fraction, y: plot.maxY))
                context.stroke(line, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
            }
            var middle = Path()
            middle.move(to: CGPoint(x: plot.minX, y: plot.midY))
            middle.addLine(to: CGPoint(x: plot.maxX, y: plot.midY))
            context.stroke(middle, with: .color(.white.opacity(0.10)), lineWidth: 0.7)

            guard let data = model.histogram else { return }

            func fillPath(_ bins: [Float]) -> Path {
                var path = Path()
                guard bins.count > 1 else { return path }
                path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                for (index, value) in bins.enumerated() {
                    let x = plot.minX + plot.width * CGFloat(index) / CGFloat(bins.count - 1)
                    let y = plot.maxY - plot.height * CGFloat(value)
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                path.closeSubpath()
                return path
            }

            context.fill(fillPath(data.red), with: .color(.red.opacity(0.45)))
            context.fill(fillPath(data.green), with: .color(.green.opacity(0.40)))
            context.fill(fillPath(data.blue), with: .color(.blue.opacity(0.45)))
            context.stroke(fillPath(data.luma), with: .color(.white.opacity(0.85)), lineWidth: 1.2)
        }
        .monitorCardBackground()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("直方图")
    }
}
