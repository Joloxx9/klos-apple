#if !os(tvOS)
import AVKit
import SwiftUI

/// Full-screen viewer on iPhone, iPad and Mac. Swipe (or the arrow keys and
/// buttons) between assets; photos zoom with a pinch or a double tap; videos
/// play with system controls; a Live / Motion Photo plays its motion once
/// when shown and again while pressed.
struct KlosPhotoViewer: View {
    let state: KlosPhotoViewerState

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var index: Int
    @State private var showInfo = false
    @State private var chromeVisible = true
    @State private var dragOffset: CGFloat = 0
    @State private var zoomed = false

    init(state: KlosPhotoViewerState) {
        self.state = state
        _index = State(initialValue: state.index)
    }

    private var assets: [KlosPhotoAsset] {
        // The grid may have loaded more since the viewer opened.
        if let timeline = state.timeline, timeline.assets.count >= state.assets.count {
            return timeline.assets
        }
        return state.assets
    }

    var body: some View {
        let list = assets
        ZStack {
            Color.black.ignoresSafeArea()
            if list.indices.contains(index) {
                KlosPhotoPage(asset: list[index], zoomed: $zoomed, onTap: { withAnimation { chromeVisible.toggle() } })
                    .id(list[index].id)
                    .offset(x: dragOffset)
                    .gesture(
                        DragGesture(minimumDistance: 30)
                            .onChanged { value in
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    dragOffset = value.translation.width
                                }
                            }
                            .onEnded { value in
                                let dx = value.translation.width, dy = value.translation.height
                                withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                                if abs(dx) > 80, abs(dx) > abs(dy) {
                                    step(dx < 0 ? 1 : -1)
                                } else if dy > 140, abs(dy) > abs(dx) {
                                    dismiss()
                                }
                            },
                        // A drag on a zoomed photo moves the photo, not the page.
                        including: zoomed ? .subviews : .all
                    )
            }
            if chromeVisible, list.indices.contains(index) {
                chrome(list[index], count: list.count)
            }
        }
        .sheet(isPresented: $showInfo) {
            if list.indices.contains(index) {
                KlosPhotoInfo(asset: list[index])
                    .presentationDetents([.medium, .large])
            }
        }
        #if os(macOS)
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
        #endif
        .onChange(of: index) { _, now in
            if let timeline = state.timeline, now >= timeline.assets.count - 10 {
                Task { await timeline.loadMore() }
            }
        }
    }

    private func step(_ delta: Int) {
        let next = index + delta
        if assets.indices.contains(next) {
            zoomed = false
            index = next
        }
    }

    private func chrome(_ asset: KlosPhotoAsset, count: Int) -> some View {
        VStack {
            HStack(spacing: 14) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3.weight(.semibold))
                }
                .accessibilityLabel(KlosPhotoText.close(locale))
                if asset.moves { KlosMotionBadge(asset: asset) }
                Spacer()
                Button { showInfo = true } label: {
                    Image(systemName: "info.circle").font(.title3)
                }
                .accessibilityLabel(KlosPhotoText.info(locale))
                if let original = asset.originalUrl, let url = URL(string: original) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up").font(.title3)
                    }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
            Spacer()
            HStack {
                if index > 0 {
                    Button { step(-1) } label: { Image(systemName: "chevron.left").font(.title2) }
                }
                Spacer()
                Text(KlosPhotoDates.full(asset, locale: locale))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if index < count - 1 {
                    Button { step(1) } label: { Image(systemName: "chevron.right").font(.title2) }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        }
    }
}

/// One asset in the viewer.
struct KlosPhotoPage: View {
    let asset: KlosPhotoAsset
    @Binding var zoomed: Bool
    let onTap: () -> Void

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var playingMotion = true
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if asset.kind == .video {
                videoPage
            } else {
                stillPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: scale > 1.01) { _, now in zoomed = now }
    }

    @ViewBuilder
    private var videoPage: some View {
        if let player {
            VideoPlayer(player: player)
                .onDisappear { player.pause() }
        } else {
            ZStack {
                if let preview = asset.previewUrl {
                    AsyncImageView(url: preview, contentMode: .fit, placeholderSymbol: nil)
                }
                ProgressView().tint(.white)
            }
            .onAppear {
                if let s = asset.videoUrl, let url = URL(string: s) {
                    let p = AVPlayer(url: url)
                    player = p
                    p.play()
                }
            }
        }
    }

    private var stillPage: some View {
        ZStack {
            if let preview = asset.previewUrl {
                AsyncImageView(url: preview, contentMode: .fit, placeholderSymbol: nil)
            }
            if asset.moves, let s = asset.videoUrl, let url = URL(string: s), scale <= 1.01 {
                KlosMotionOverlay(url: url, muted: asset.kind == .motion, playing: $playingMotion)
            }
        }
        .scaleEffect(scale)
        .offset(offset)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            withAnimation(.spring(duration: 0.3)) {
                if scale > 1 {
                    scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero
                } else {
                    scale = 2.5; baseScale = 2.5
                }
            }
        }
        .onTapGesture(count: 1) { onTap() }
        .onLongPressGesture(minimumDuration: 0.25, maximumDistance: 20) {
        } onPressingChanged: { pressing in
            if asset.moves && scale <= 1.01 { playingMotion = pressing }
        }
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in scale = max(1, min(6, baseScale * value.magnification)) }
                .onEnded { _ in
                    baseScale = scale
                    if scale <= 1.01 { withAnimation { offset = .zero; baseOffset = .zero } }
                }
        )
        .simultaneousGesture(
            DragGesture()
                .onChanged { value in
                    guard scale > 1.01 else { return }
                    offset = CGSize(width: baseOffset.width + value.translation.width,
                                    height: baseOffset.height + value.translation.height)
                }
                .onEnded { _ in baseOffset = offset },
            including: scale > 1.01 ? .all : .subviews
        )
    }
}

/// The asset's details: date, file, camera and place.
struct KlosPhotoInfo: View {
    let asset: KlosPhotoAsset
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                row(.taken, KlosPhotoDates.full(asset, locale: locale))
                row(.file, asset.fileName)
                row(.album, asset.albumName)
                row(.size, ByteCountFormatter.string(fromByteCount: asset.fileSize, countStyle: .file))
                if asset.width > 0 {
                    row(.dimensions, "\(asset.width) × \(asset.height)"
                        + (asset.durationMs > 0 ? " · \(KlosPhotoDates.duration(asset.durationMs))" : ""))
                }
                if let camera = cameraText { row(.camera, camera) }
                if let lat = asset.latitude, let lon = asset.longitude {
                    Section(KlosPhotoText.location(locale)) {
                        Text(String(format: "%.5f, %.5f", lat, lon)).monospacedDigit()
                        if let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=\(lat),\(lon)") {
                            Link(destination: url) { Label("Maps", systemImage: "map") }
                        }
                    }
                }
            }
            .navigationTitle(KlosPhotoText.details(locale))
        }
    }

    private var cameraText: String? {
        var parts: [String] = []
        if let c = asset.camera, !c.isEmpty { parts.append(c) }
        var exposure: [String] = []
        if let f = asset.fNumber, f > 0 { exposure.append(String(format: "ƒ/%.1f", f)) }
        if let e = asset.exposure, !e.isEmpty { exposure.append("\(e) s") }
        if let fl = asset.focalLength, fl > 0 { exposure.append(String(format: "%.1f mm", fl)) }
        if let iso = asset.iso, iso > 0 { exposure.append("ISO \(iso)") }
        if !exposure.isEmpty { parts.append(exposure.joined(separator: " · ")) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private func row(_ label: KlosPhotoText, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label(locale)).font(.caption).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}
#endif
