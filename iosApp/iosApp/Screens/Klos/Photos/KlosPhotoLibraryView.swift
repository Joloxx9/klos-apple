#if !os(tvOS)
import AVKit
import SwiftUI

/// A Kłos photo library on iPhone, iPad and Mac: a day-grouped timeline and
/// the library's folders as albums, opening a full-screen viewer. Album
/// navigation stays inside the view, so it works under any host chrome.
struct KlosPhotoLibraryView: View {
    let library: Library

    @Environment(\.locale) private var locale
    @State private var tab: Tab = .timeline
    @State private var timeline: KlosPhotoTimeline
    @State private var albumTrail: [KlosPhotoAlbum] = []
    @State private var viewer: KlosPhotoViewerState?

    enum Tab: Hashable { case timeline, albums }

    init(library: Library) {
        self.library = library
        _timeline = State(initialValue: KlosPhotoTimeline(libraryId: library.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch tab {
            case .timeline:
                KlosPhotoTimelineGrid(timeline: timeline) { assets, index in
                    viewer = KlosPhotoViewerState(assets: assets, index: index, timeline: timeline)
                }
            case .albums:
                KlosPhotoAlbumsView(
                    libraryId: library.id,
                    parent: albumTrail.last?.id,
                    onEnter: { albumTrail.append($0) }
                ) { assets, index, source in
                    viewer = KlosPhotoViewerState(assets: assets, index: index, timeline: source)
                }
                .id(albumTrail.last?.id ?? "")
            }
        }
        .task {
            if !timeline.loadedOnce { await timeline.loadMore() }
        }
        #if os(iOS)
        .fullScreenCover(item: $viewer) { state in
            KlosPhotoViewer(state: state)
        }
        #else
        .sheet(item: $viewer) { state in
            KlosPhotoViewer(state: state)
                .frame(minWidth: 900, minHeight: 640)
        }
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if tab == .albums, !albumTrail.isEmpty {
                    Button {
                        albumTrail.removeLast()
                    } label: {
                        Image(systemName: "chevron.backward").font(.title3.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                }
                Text(tab == .albums ? (albumTrail.last?.name ?? library.name) : library.name)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                Spacer()
                if tab == .timeline {
                    Menu {
                        ForEach(KlosPhotoFilter.allCases, id: \.self) { f in
                            Button {
                                Task { await timeline.setFilter(f) }
                            } label: {
                                if timeline.filter == f {
                                    Label(f.title(locale), systemImage: "checkmark")
                                } else {
                                    Text(f.title(locale))
                                }
                            }
                        }
                    } label: {
                        Image(systemName: timeline.filter == .all
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                            .font(.title3)
                    }
                }
            }
            Picker("", selection: $tab) {
                Text(KlosPhotoText.photos(locale)).tag(Tab.timeline)
                Text(KlosPhotoText.albums(locale)).tag(Tab.albums)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// What the viewer opens on: the assets of the grid it was opened from.
struct KlosPhotoViewerState: Identifiable {
    let id = UUID()
    let assets: [KlosPhotoAsset]
    let index: Int
    let timeline: KlosPhotoTimeline?
}

/// The day-grouped square grid of one timeline.
struct KlosPhotoTimelineGrid: View {
    let timeline: KlosPhotoTimeline
    var header: AnyView? = nil
    var emptyText: KlosPhotoText = .empty
    let onOpen: ([KlosPhotoAsset], Int) -> Void

    @Environment(\.locale) private var locale
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var minTile: CGFloat { sizeClass == .compact ? 96 : 140 }
    #else
    private let minTile: CGFloat = 150
    #endif

    var body: some View {
        ScrollView {
            if let header { header }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: minTile), spacing: 2)],
                spacing: 2,
                pinnedViews: [.sectionHeaders]
            ) {
                ForEach(timeline.days, id: \.key) { day in
                    Section {
                        ForEach(day.assets) { asset in
                            KlosPhotoTile(asset: asset)
                                .onTapGesture {
                                    let all = timeline.assets
                                    onOpen(all, all.firstIndex(of: asset) ?? 0)
                                }
                                .onAppear {
                                    if asset.id == timeline.assets.last?.id {
                                        Task { await timeline.loadMore() }
                                    }
                                }
                        }
                    } header: {
                        Text(day.assets.first.map { KlosPhotoDates.dayTitle($0, locale: locale) } ?? day.key)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.bar)
                    }
                }
            }
            if timeline.isLoading {
                ProgressView().padding(24)
            } else if timeline.failed {
                VStack(spacing: 12) {
                    Text(KlosPhotoText.loadError(locale)).foregroundStyle(.secondary)
                    Button(KlosPhotoText.retry(locale)) { Task { await timeline.loadMore() } }
                }
                .padding(32)
            } else if timeline.loadedOnce && timeline.assets.isEmpty {
                Text(emptyText(locale))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(40)
            }
        }
        .refreshable { await timeline.reload() }
    }
}

/// One square tile of the grid.
struct KlosPhotoTile: View {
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
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").font(.system(size: 9))
                        Text(KlosPhotoDates.duration(asset.durationMs))
                            .font(.caption2.monospacedDigit().weight(.medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                    .padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if asset.moves {
                    Image(systemName: asset.kind == .live ? "livephoto" : "dot.circle.viewfinder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .contentShape(Rectangle())
            .accessibilityLabel(asset.fileName)
            .accessibilityAddTraits(.isButton)
    }
}

/// The albums inside one album (or the library's top level), then the
/// album's own photos.
struct KlosPhotoAlbumsView: View {
    let libraryId: Int
    let parent: String?
    let onEnter: (KlosPhotoAlbum) -> Void
    let onOpen: ([KlosPhotoAsset], Int, KlosPhotoTimeline?) -> Void

    @Environment(\.locale) private var locale
    @State private var albums: KlosPhotoAlbums?
    @State private var failed = false
    @State private var timeline: KlosPhotoTimeline?

    var body: some View {
        content
            .task {
                guard albums == nil else { return }
                await load()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let timeline {
            KlosPhotoTimelineGrid(
                timeline: timeline,
                header: albums.flatMap { $0.albums.isEmpty ? nil : AnyView(albumGrid($0.albums)) },
                emptyText: .emptyAlbum
            ) { assets, index in
                onOpen(assets, index, timeline)
            }
        } else if let albums {
            ScrollView {
                if albums.albums.isEmpty {
                    Text(KlosPhotoText.empty(locale))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(40)
                } else {
                    albumGrid(albums.albums)
                }
            }
        } else if failed {
            VStack(spacing: 12) {
                Text(KlosPhotoText.loadError(locale)).foregroundStyle(.secondary)
                Button(KlosPhotoText.retry(locale)) { Task { await load() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func albumGrid(_ list: [KlosPhotoAlbum]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
            ForEach(list) { album in
                Button {
                    onEnter(album)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let url = album.thumbnailUrl {
                                    AsyncImageView(url: url, contentMode: .fill, placeholderSymbol: "folder")
                                } else {
                                    Image(systemName: "folder").font(.largeTitle).foregroundStyle(.secondary)
                                }
                            }
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(album.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(KlosPhotoText.items(locale, count: album.count))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
    }

    private func load() async {
        failed = false
        do {
            let result = try await KlosPhotoAPI.albums(libraryId: libraryId, parent: parent)
            albums = result
            if parent != nil {
                let t = KlosPhotoTimeline(libraryId: libraryId, album: parent)
                timeline = t
                await t.loadMore()
            }
        } catch {
            failed = true
        }
    }
}
#endif
