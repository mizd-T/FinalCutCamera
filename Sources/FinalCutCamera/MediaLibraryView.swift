import AVKit
import SwiftUI

private struct PlayableClip: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct MediaLibraryView: View {
    @ObservedObject var camera: CameraSession
    @Environment(\.dismiss) private var dismiss
    @State private var selectedClip: PlayableClip?
    @State private var pendingDeletion: URL?

    var body: some View {
        NavigationStack {
            Group {
                if camera.recordedVideos.isEmpty {
                    ContentUnavailableView(
                        "暂无录制内容",
                        systemImage: "film",
                        description: Text("录制的视频会显示在这里。")
                    )
                } else {
                    List {
                        ForEach(camera.recordedVideos, id: \.absoluteString) { url in
                            HStack(spacing: 12) {
                                Button {
                                    selectedClip = PlayableClip(url: url)
                                } label: {
                                    Image(systemName: "play.rectangle.fill")
                                        .font(.system(size: 28))
                                        .frame(width: 42, height: 42)
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(url.deletingPathExtension().lastPathComponent)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text("MOV · \(fileSize(for: url))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 4)

                                ShareLink(item: url) {
                                    Image(systemName: "square.and.arrow.up")
                                        .frame(width: 34, height: 40)
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button(role: .destructive) {
                                        pendingDeletion = url
                                    } label: {
                                        Label("删除视频", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 30, height: 40)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("媒体")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear { camera.refreshRecordings() }
        .sheet(item: $selectedClip) { clip in
            ClipPlayerView(url: clip.url)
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
                    camera.deleteRecording(at: url)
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

    private func fileSize(for url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

private struct ClipPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer

    init(url: URL) {
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .background(.black)
                .navigationTitle("视频预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
        }
        .onAppear { player.play() }
        .onDisappear { player.pause() }
    }
}
