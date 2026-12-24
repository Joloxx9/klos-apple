import AVFoundation
import SwiftUI

/// A bare AVPlayerLayer: a Live / Motion Photo's motion drawn over its still,
/// with no controls.
#if os(macOS)
struct KlosPlayerLayer: NSViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = gravity
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView.layer as? AVPlayerLayer)?.player = player
        (nsView.layer as? AVPlayerLayer)?.videoGravity = gravity
    }
}
#else
final class KlosPlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct KlosPlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> KlosPlayerLayerUIView {
        let view = KlosPlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: KlosPlayerLayerUIView, context: Context) {
        uiView.playerLayer.player = player
        uiView.playerLayer.videoGravity = gravity
    }
}
#endif

/// Plays a Live / Motion Photo's motion once over its still while `playing`
/// is on, and turns it off when the motion ends.
struct KlosMotionOverlay: View {
    let url: URL
    let muted: Bool
    var gravity: AVLayerVideoGravity = .resizeAspect
    @Binding var playing: Bool

    @State private var player = AVPlayer()

    var body: some View {
        KlosPlayerLayer(player: player, gravity: gravity)
            .opacity(playing ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: playing)
            .task(id: playing) {
                if player.currentItem == nil {
                    player.replaceCurrentItem(with: AVPlayerItem(url: url))
                    player.isMuted = muted
                    player.actionAtItemEnd = .pause
                }
                if playing {
                    await player.seek(to: .zero)
                    player.play()
                } else {
                    player.pause()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
                if (note.object as? AVPlayerItem) === player.currentItem {
                    playing = false
                }
            }
            .onDisappear { player.pause() }
            .allowsHitTesting(false)
    }
}

/// The LIVE / MOTION mark.
struct KlosMotionBadge: View {
    let asset: KlosPhotoAsset
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: asset.kind == .live ? "livephoto" : "dot.circle.viewfinder")
                .font(.caption2.weight(.semibold))
            Text(asset.kind == .live ? KlosPhotoText.live(locale) : KlosPhotoText.motion(locale))
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black.opacity(0.55), in: Capsule())
    }
}
