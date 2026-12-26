import SwiftUI

/// Who is on screen, in the player's top trailing corner while it is paused
/// with its controls up. The server is asked on the first pause of a file. It
/// takes no touches and no focus, so the players keep theirs.
struct KlosOnScreenPanel: View {
    let viewModel: PlayerViewModel

    @Environment(\.locale) private var locale
    @State private var loaded: (target: KlosOnScreenTarget, data: KlosOnScreen?)?
    @State private var settled = false

    /// The file to show people for: set only while the panel may show.
    private var target: KlosOnScreenTarget? {
        guard !viewModel.isPlaying, viewModel.showControls, !viewModel.isScrubbing,
              !viewModel.isStartingPlayback, !viewModel.showNextUpScreen, viewModel.error == nil,
              viewModel.subtitleSync.notice == nil else { return nil }
        #if os(tvOS)
        guard !viewModel.isHUDPresented else { return nil }
        #endif
        return viewModel.klosOnScreenTarget
    }

    private var people: [KlosOnScreen.Person] {
        guard settled, let target, let loaded, loaded.target == target, let data = loaded.data else { return [] }
        return data.people(at: viewModel.currentTime)
    }

    var body: some View {
        GeometryReader { proxy in
            let top = Self.top(proxy.size)
            // Whole rows only, clear of the timeline: nothing here scrolls.
            let rows = max(1, Int((proxy.size.height - top - Self.bottomClearance(proxy.size)) / Self.rowHeight))
            let shown = Array(people.prefix(rows))
            ZStack(alignment: .topTrailing) {
                Color.clear
                if !shown.isEmpty {
                    list(shown)
                        .padding(.top, top)
                        .padding(.trailing, Self.trailing)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: shown)
        }
        .allowsHitTesting(false)
        .task(id: target) {
            settled = false
            // A pause this long is one to look at the screen, not a seek.
            guard let target, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            if loaded?.target != target {
                let data = await KlosOnScreen.read(target)
                guard !Task.isCancelled else { return }
                loaded = (target, data)
            }
            settled = true
        }
    }

    private func list(_ people: [KlosOnScreen.Person]) -> some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Text(verbatim: locale.language.languageCode == .polish ? "Na ekranie" : "On screen")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.65))
            ForEach(people, id: \.self) { person in
                HStack(spacing: 10) {
                    face(person)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: person.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        if let character = person.character, !character.isEmpty {
                            Text(verbatim: character)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func face(_ person: KlosOnScreen.Person) -> some View {
        ZStack {
            Color.white.opacity(0.12)
            Text(verbatim: String(person.name.prefix(1)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            if let url = person.photoUrl, !url.isEmpty {
                AsyncImageView(url: url, contentMode: .fill, placeholderSymbol: nil)
            }
        }
        .frame(width: Self.faceSize, height: Self.faceSize)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    #if os(tvOS)
    private static let width: CGFloat = 420
    private static let faceSize: CGFloat = 72
    private static let spacing: CGFloat = 14
    private static let padding: CGFloat = 24
    private static let trailing: CGFloat = 80
    private static func bottomClearance(_ size: CGSize) -> CGFloat { 420 }
    private static func top(_ size: CGSize) -> CGFloat { 60 }
    #elseif os(macOS)
    private static let width: CGFloat = 250
    private static let faceSize: CGFloat = 40
    private static let spacing: CGFloat = 10
    private static let padding: CGFloat = 14
    private static let trailing: CGFloat = 24
    private static func bottomClearance(_ size: CGSize) -> CGFloat { 220 }
    private static func top(_ size: CGSize) -> CGFloat { 72 }
    #else
    private static let width: CGFloat = 210
    private static let faceSize: CGFloat = 36
    private static let spacing: CGFloat = 8
    private static let padding: CGFloat = 12
    private static let trailing: CGFloat = 16
    /// In portrait it stays above the transport buttons in the middle.
    private static func bottomClearance(_ size: CGSize) -> CGFloat {
        size.width < size.height ? size.height / 2 + 80 : 160
    }
    /// Below the top bar, which takes two rows in portrait.
    private static func top(_ size: CGSize) -> CGFloat {
        size.width < size.height ? 112 : 64
    }
    #endif

    private static var rowHeight: CGFloat { faceSize + spacing }
}
