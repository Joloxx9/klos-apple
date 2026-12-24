#if os(tvOS)
import AVKit
import SwiftUI

/// A Kłos photo library on Apple TV: the timeline or the albums as a focus
/// grid, opening a full-screen viewer driven by the remote. Left and right
/// move between assets, select plays a Live / Motion Photo's motion again.
struct TVKlosPhotoLibraryView: View {
    let library: Library
    var focusRequest: Int = 0
    var isTopMenuFocused: Bool = false
    let onMoveUp: (() -> Void)?

    @Environment(\.locale) private var locale
    @State private var tab: Tab = .timeline
    @State private var timeline: KlosPhotoTimeline
    @State private var albumTrail: [KlosPhotoAlbum] = []
    @State private var albumData: KlosPhotoAlbums?
    @State private var albumTimeline: KlosPhotoTimeline?
    @State private var albumsFailed = false
    @State private var viewer: TVKlosViewerState?

    enum Tab: Hashable { case timeline, albums }

    init(library: Library, focusRequest: Int = 0, isTopMenuFocused: Bool = false, onMoveUp: (() -> Void)?) {
        self.library = library
        self.focusRequest = focusRequest
        self.isTopMenuFocused = isTopMenuFocused
        self.onMoveUp = onMoveUp
        _timeline = State(initialValue: KlosPhotoTimeline(libraryId: library.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 20) {
                    Button(KlosPhotoText.photos(locale)) { tab = .timeline }
                        .buttonStyle(.bordered)
                        .tint(tab == .timeline ? .accentColor : nil)
                    Button(KlosPhotoText.albums(locale)) {
                        tab = .albums
                        albumTrail = []
                        Task { await loadAlbums() }
                    }
                    .buttonStyle(.bordered)
                    .tint(tab == .albums ? .accentColor : nil)
                    if tab == .timeline {
                        ForEach(KlosPhotoFilter.allCases, id: \.self) { f in
                            Button(f.title(locale)) { Task { await timeline.setFilter(f) } }
                                .buttonStyle(.bordered)
                                .tint(timeline.filter == f ? .accentColor : nil)
                        }
                    } else if !albumTrail.isEmpty {
                        Button {
                            leaveAlbum()
                        } label: {
                            Label(albumTrail.last?.name ?? "", systemImage: "chevron.backward")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .onMoveCommand { direction in
                    if direction == .up { onMoveUp?() }
                }

                if tab == .timeline {
                    grid(timeline)
                } else {
                    if let albums = albumData?.albums, !albums.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 5), spacing: 50) {
                            ForEach(albums) { album in
                                Button {
                                    albumTrail.append(album)
                                    Task { await loadAlbums() }
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Color.clear
                                            .aspectRatio(1, contentMode: .fit)
                                            .overlay {
                                                if let url = album.thumbnailUrl {
                                                    AsyncImageView(url: url, contentMode: .fill, placeholderSymbol: "folder")
                                                } else {
                                                    Image(systemName: "folder").font(.system(size: 60))
                                                }
                                            }
                                            .clipShape(RoundedRectangle(cornerRadius: 16))
                                        Text(album.name).font(.headline).lineLimit(1)
                                        Text(KlosPhotoText.items(locale, count: album.count))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    if albumsFailed {
                        Text(KlosPhotoText.loadError(locale)).foregroundStyle(.secondary)
                        Button(KlosPhotoText.retry(locale)) { Task { await loadAlbums() } }
                    } else if albumData == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let albumTimeline {
                        grid(albumTimeline)
                    } else if albumData?.albums.isEmpty == true {
                        Text(KlosPhotoText.empty(locale)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 80)
            .padding(.top, TVTopMenuLayout.contentTopInset)
            .padding(.bottom, 60)
        }
        .task {
            if !timeline.loadedOnce { await timeline.loadMore() }
        }
        // Back leaves an album before it leaves the library.
        .onExitCommand(perform: tab == .albums && !albumTrail.isEmpty ? { leaveAlbum() } : nil)
        .fullScreenCover(item: $viewer) { state in
            TVKlosPhotoViewer(state: state)
        }
    }

    private func grid(_ source: KlosPhotoTimeline) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: 6), spacing: 24) {
                ForEach(source.assets) { asset in
                    Button {
                        let all = source.assets
                        viewer = TVKlosViewerState(timeline: source, index: all.firstIndex(of: asset) ?? 0)
                    } label: {
                        KlosTVPhotoTile(asset: asset)
                    }
                    .buttonStyle(.card)
                    .onAppear {
                        if asset.id == source.assets.last?.id {
                            Task { await source.loadMore() }
                        }
                    }
                }
            }
            if source.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if source.failed {
                Button(KlosPhotoText.retry(locale)) { Task { await source.loadMore() } }
            } else if source.loadedOnce && source.assets.isEmpty {
                Text(KlosPhotoText.empty(locale)).foregroundStyle(.secondary)
            }
        }
    }

    private func leaveAlbum() {
        guard !albumTrail.isEmpty else { return }
        albumTrail.removeLast()
        Task { await loadAlbums() }
    }

    private func loadAlbums() async {
        let parent = albumTrail.last?.id
        albumData = nil
        albumTimeline = nil
        albumsFailed = false
        let result = try? await KlosPhotoAPI.albums(libraryId: library.id, parent: parent)
        // A slow answer must not replace the album opened since.
        guard albumTrail.last?.id == parent else { return }
        guard let result else {
            albumsFailed = true
            return
        }
        albumData = result
        if let parent {
            let t = KlosPhotoTimeline(libraryId: library.id, album: parent)
            albumTimeline = t
            await t.loadMore()
        }
    }
}

struct KlosTVPhotoTile: View {
    let asset: KlosPhotoAsset

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url = asset.thumbnailUrl {
                    AsyncImageView(url: url, contentMode: .fill, placeholderSymbol: nil)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if asset.kind == .video {
                    Label(KlosPhotoDates.duration(asset.durationMs), systemImage: "play.fill")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if asset.moves {
                    KlosMotionBadge(asset: asset).padding(8)
                }
            }
    }
}

struct TVKlosViewerState: Identifiable {
    let id = UUID()
    let timeline: KlosPhotoTimeline
    let index: Int
}

/// The Apple TV viewer.
struct TVKlosPhotoViewer: View {
    let state: TVKlosViewerState

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var index: Int
    @State private var playingMotion = true
    @State private var showInfo = false
    @FocusState private var focused: Bool

    init(state: TVKlosViewerState) {
        self.state = state
        _index = State(initialValue: state.index)
    }

    var body: some View {
        let assets = state.timeline.assets
        ZStack {
            Color.black.ignoresSafeArea()
            if assets.indices.contains(index) {
                let asset = assets[index]
                Group {
                    if asset.kind == .video, let s = asset.videoUrl, let url = URL(string: s) {
                        TVKlosVideo(url: url).id(asset.id)
                    } else {
                        ZStack {
                            if let preview = asset.previewUrl {
                                AsyncImageView(url: preview, contentMode: .fit, placeholderSymbol: nil)
                            }
                            if asset.moves, let s = asset.videoUrl, let url = URL(string: s) {
                                KlosMotionOverlay(url: url, muted: asset.kind == .motion, playing: $playingMotion)
                            }
                        }
                        .id(asset.id)
                        .focusable()
                        .focused($focused)
                        .onPlayPauseCommand { if asset.moves { playingMotion.toggle() } }
                        .onTapGesture { if asset.moves { playingMotion = true } }
                        .onMoveCommand { direction in
                            switch direction {
                            case .left: step(-1, count: assets.count)
                            case .right: step(1, count: assets.count)
                            case .down: showInfo.toggle()
                            default: break
                            }
                        }
                    }
                }
                .ignoresSafeArea()
                if showInfo {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(KlosPhotoDates.full(asset, locale: locale)).font(.headline)
                        Text(asset.fileName).font(.subheadline)
                        if let camera = asset.camera, !camera.isEmpty { Text(camera).font(.subheadline) }
                        if asset.width > 0 {
                            Text("\(asset.width) × \(asset.height)").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(30)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(60)
                }
            }
        }
        .onAppear { focused = true }
        .onExitCommand { dismiss() }
        .onChange(of: index) { _, now in
            playingMotion = true
            focused = true
            if now >= state.timeline.assets.count - 10 {
                Task { await state.timeline.loadMore() }
            }
        }
    }

    private func step(_ delta: Int, count: Int) {
        let next = index + delta
        if next >= 0 && next < count { index = next }
    }
}

/// A video with the system player UI.
struct TVKlosVideo: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        let player = AVPlayer(url: url)
        vc.player = player
        player.play()
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: ()) {
        vc.player?.pause()
    }
}
#endif
