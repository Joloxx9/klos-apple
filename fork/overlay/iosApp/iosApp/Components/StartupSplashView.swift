import SwiftUI

/// The Kłos splash: the mark grows in, then the Kłos lockup takes its place.
/// Played on every launch over the app as it loads. It replaces upstream's
/// splash at build time (fork/apply-brand.sh); upstream's keyframes in
/// `StartupSplashAnimation.swift` stay in the tree, unused.
struct StartupSplashView: View {
    private static let holdDuration: Duration = .milliseconds(2600)

    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var markVisible = false
    @State private var lockupVisible = false

    var body: some View {
        ZStack {
            Color.siloBackground.ignoresSafeArea()

            GeometryReader { proxy in
                let width = surfaceWidth(in: proxy.size)
                ZStack {
                    Image("SiloMark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: width * 0.42)
                        .scaleEffect(markVisible ? 1 : 0.7)
                        .opacity(markVisible && !lockupVisible ? 1 : 0)
                    Image("SiloWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: width)
                        .scaleEffect(lockupVisible ? 1 : 0.92)
                        .opacity(lockupVisible ? 1 : 0)
                }
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .ignoresSafeArea()
        }
        .accessibilityLabel(.shellSplashLoading)
        .task {
            if reduceMotion {
                lockupVisible = true
            } else {
                withAnimation(.easeOut(duration: 0.5)) { markVisible = true }
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.6)) { lockupVisible = true }
            }
            try? await Task.sleep(for: reduceMotion ? .seconds(1) : Self.holdDuration)
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }

    private func surfaceWidth(in container: CGSize) -> CGFloat {
        #if os(tvOS)
        return min(container.width * 0.25, 440)
        #elseif os(iOS)
        return min(container.width * 0.6, 320)
        #else
        return min(container.width * 0.5, 360)
        #endif
    }
}

extension EnvironmentValues {
    /// True while the startup splash covers the app being built underneath it.
    @Entry var isStartupSplashVisible = false
}
