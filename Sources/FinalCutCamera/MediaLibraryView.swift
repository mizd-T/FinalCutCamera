import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Media browser like Apple's: large player, scrubbable timeline,
/// filmstrip of recordings along the bottom, share / play-pause /
/// mute / delete toolbar, and an all-media grid. Deletion stays
/// limited to app-managed files via CameraSession.deleteRecording.
struct MediaLibraryView: View {
    @ObservedObject var camera: CameraSession
    @Environment(\.dismiss) private var dismiss

    @State private var selectedURL: URL?
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var isMuted = false
    @State private var currentTime: Double = 0
    @State private var duration: Double = 0
    @State private var isScrubbing = false
    @State private var showGrid = false
    @State private var pendingDeletion: URL?
    @State private var clipInfo: ClipInfo?
    @State private var thumbnails: [URL: UIImage] = [:]
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?

    private struct ClipInfo {
        var durationText: String
        var formatText: String
        var sizeText: String
        var dateText: String
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if camera.recordedVideos.isEmpty {
                emptyState
            } else if showGrid {
                gridView
            } else {
                browserView
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            camera.refreshRecordings()
            if selectedURL == nil {
                selectedURL = camera.recordedVideos.first
            }
            if let selectedURL {
                loadClip(selectedURL, autoplay: true)
            }
            loadThumbnails()
        }
        .onDisappear {
            teardownPlayer()
        }
        .onChange(of: camera.recordedVideos) { _, videos in
            loadThumbnails()
            if let selectedURL, !videos.contains(selectedURL) {
                self.selectedURL = videos.first
                if let first = videos.first {
                    loadClip(first, autoplay: false)
                } else {
                    teardownPlayer()
                }
            } else if selectedURL == nil, let first = videos.first {
                selectedURL = first
                loadClip(first, autoplay: false)
            }
        }
        .confirmationDialog(
            "删除这段视频？",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let url = pendingDeletion {
                    deleteClip(url)
                }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("删除后无法从应用内恢复。")
        }
    }

    // MARK: - Browser (player + timeline + filmstrip)

    private var browserView: some View {
        VStack(spacing: 0) {
            topBar

            ZStack {
                Color.black
                if let player {
                    PlayerLayerView(player: player)
                }
                if !isPlaying {
                    Button {
                        togglePlayback()
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 58))
                            .foregroundStyle(.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放")
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipped()

            if let clipInfo {
                HStack(spacing: 8) {
                    Text(clipInfo.durationText)
                    Text("·")
                    Text(clipInfo.formatText)
                    Text("·")
                    Text(clipInfo.sizeText)
                    Spacer(minLength: 4)
                    Text(clipInfo.dateText)
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }

            timeline
                .padding(.horizontal, 16)
                .padding(.top, 8)

            toolbar
                .padding(.horizontal, 20)
                .padding(.vertical, 10)

            filmstrip
                .padding(.bottom, 14)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                showGrid = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13, weight: .semibold))
                    Text("全部媒体")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(.white.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            Text("媒体")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭，返回相机")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var timeline: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { min(currentTime, max(duration, 0.01)) },
                    set: { currentTime = $0 }
                ),
                in: 0...max(duration, 0.01)
            ) { editing in
                isScrubbing = editing
                if !editing {
                    seek(to: currentTime)
                }
            }
            .tint(.yellow)

            HStack {
                Text(timeText(currentTime))
                Spacer()
                Text("-" + timeText(max(duration - currentTime, 0)))
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.62))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            if let selectedURL {
                ShareLink(item: selectedURL) {
                    toolbarIcon("square.and.arrow.up", label: "分享")
                }
                .buttonStyle(.plain)
            } else {
                toolbarIcon("square.and.arrow.up", label: "分享")
                    .opacity(0.35)
            }

            Spacer()

            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "暂停" : "播放")

            Spacer()

            Button {
                isMuted.toggle()
                player?.isMuted = isMuted
            } label: {
                toolbarIcon(
                    isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    label: isMuted ? "取消静音" : "静音"
                )
            }
            .buttonStyle(.plain)

            Spacer()

            Button(role: .destructive) {
                pendingDeletion = selectedURL
            } label: {
                toolbarIcon("trash", label: "删除")
            }
            .buttonStyle(.plain)
            .disabled(selectedURL == nil)
            .opacity(selectedURL == nil ? 0.35 : 1)
        }
    }

    private func toolbarIcon(_ symbol: String, label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(.white.opacity(0.92))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(label)
    }

    private var filmstrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(camera.recordedVideos, id: \.absoluteString) { url in
                    Button {
                        selectClip(url)
                    } label: {
                        thumbnailImage(for: url)
                            .frame(width: 92, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        url == selectedURL ? Color.yellow : .white.opacity(0.14),
                                        lineWidth: url == selectedURL ? 2.5 : 1
                                    )
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("录像 \(url.deletingPathExtension().lastPathComponent)")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - All-media grid

    private var gridView: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    showGrid = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.yellow)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text("全部媒体")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭，返回相机")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(camera.recordedVideos, id: \.absoluteString) { url in
                        Button {
                            selectClip(url)
                            showGrid = false
                        } label: {
                            thumbnailImage(for: url)
                                .aspectRatio(16 / 9, contentMode: .fill)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(
                                            url == selectedURL ? Color.yellow : .white.opacity(0.10),
                                            lineWidth: url == selectedURL ? 2.5 : 1
                                        )
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("录像 \(url.deletingPathExtension().lastPathComponent)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭，返回相机")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Spacer()
            Image(systemName: "film")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white.opacity(0.6))
            Text("暂无录制内容")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 14)
            Text("录制的视频会显示在这里。")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 5)
            Spacer()
        }
    }

    @ViewBuilder
    private func thumbnailImage(for url: URL) -> some View {
        if let image = thumbnails[url] {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.white.opacity(0.08)
                Image(systemName: "film")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    // MARK: - Playback

    private func selectClip(_ url: URL) {
        guard url != selectedURL else { return }
        selectedURL = url
        loadClip(url, autoplay: true)
    }

    private func loadClip(_ url: URL, autoplay: Bool) {
        teardownPlayerObservers()
        let item = AVPlayerItem(url: url)
        if let player {
            player.replaceCurrentItem(with: item)
        } else {
            player = AVPlayer(playerItem: item)
        }
        player?.isMuted = isMuted
        currentTime = 0
        duration = 0
        clipInfo = nil
        installPlayerObservers(for: item)
        if autoplay {
            player?.play()
            isPlaying = true
        } else {
            isPlaying = false
        }
        loadClipInfo(for: url)
    }

    private func installPlayerObservers(for item: AVPlayerItem) {
        guard let player else { return }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { time in
            if !isScrubbing {
                currentTime = time.seconds.isFinite ? time.seconds : 0
            }
            if let itemDuration = player.currentItem?.duration.seconds,
               itemDuration.isFinite, itemDuration > 0 {
                duration = itemDuration
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { _ in
            isPlaying = false
        }
    }

    private func teardownPlayerObservers() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    private func teardownPlayer() {
        teardownPlayerObservers()
        player?.pause()
        player = nil
        isPlaying = false
    }

    private func togglePlayback() {
        guard let player else {
            if let selectedURL {
                loadClip(selectedURL, autoplay: true)
            }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            // Restart from the beginning when parked at the end.
            if duration > 0, currentTime >= duration - 0.05 {
                seek(to: 0)
            }
            player.play()
            isPlaying = true
        }
    }

    private func seek(to seconds: Double) {
        let target = CMTime(seconds: max(seconds, 0), preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func deleteClip(_ url: URL) {
        let wasSelected = url == selectedURL
        if wasSelected {
            player?.pause()
            isPlaying = false
        }
        thumbnails[url] = nil
        // CameraSession enforces app-managed-files-only and refreshes
        // recordedVideos; onChange above reselects a neighbor.
        camera.deleteRecording(at: url)
    }

    // MARK: - Clip info & thumbnails

    private func loadClipInfo(for url: URL) {
        Task {
            let asset = AVURLAsset(url: url)
            let loadedDuration = try? await asset.load(.duration)
            let tracks = try? await asset.loadTracks(withMediaType: .video)
            var formatText = "MOV"
            if let track = tracks?.first {
                let size = try? await track.load(.naturalSize)
                let transform = try? await track.load(.preferredTransform)
                let frameRate = try? await track.load(.nominalFrameRate)
                if let size {
                    var width = abs(size.width)
                    var height = abs(size.height)
                    if let transform, abs(transform.b) == 1, abs(transform.c) == 1 {
                        swap(&width, &height)
                    }
                    formatText = "\(Int(width))×\(Int(height))"
                    if let frameRate, frameRate > 0 {
                        formatText += " · \(Int(frameRate.rounded())) fps"
                    }
                }
            }
            let durationSeconds = loadedDuration?.seconds ?? 0
            let values = try? url.resourceValues(
                forKeys: [.fileSizeKey, .contentModificationDateKey]
            )
            let sizeText = ByteCountFormatter.string(
                fromByteCount: Int64(values?.fileSize ?? 0),
                countStyle: .file
            )
            let dateText: String
            if let date = values?.contentModificationDate {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd HH:mm"
                dateText = formatter.string(from: date)
            } else {
                dateText = ""
            }
            await MainActor.run {
                guard selectedURL == url else { return }
                if durationSeconds.isFinite, durationSeconds > 0 {
                    duration = durationSeconds
                }
                clipInfo = ClipInfo(
                    durationText: timeText(durationSeconds),
                    formatText: formatText,
                    sizeText: sizeText,
                    dateText: dateText
                )
            }
        }
    }

    private func loadThumbnails() {
        for url in camera.recordedVideos where thumbnails[url] == nil {
            Task {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 320, height: 320)
                let image = try? await generator.image(at: .zero).image
                await MainActor.run {
                    if let image {
                        thumbnails[url] = UIImage(cgImage: image)
                    }
                }
            }
        }
    }

    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Bare AVPlayerLayer host so the browser's own toolbar/timeline are
/// the only controls (VideoPlayer would add a second control set).
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class PlayerLayerHostView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}
