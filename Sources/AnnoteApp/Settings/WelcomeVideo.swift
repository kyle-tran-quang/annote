import AppKit
import AVKit
import SwiftUI
import AnnoteCore

/// Where the welcome's picture and video live. Both are copied into the app's Resources by `scripts/bundle.sh` from `assets/`, the same files
/// the landing page plays. A build with no bundle (`swift run`, the checks) has neither, and the welcome then draws a plain stage.
enum WelcomeMedia {
    static let videoName = "showcase", videoExt = "mp4", posterName = "showcase-poster", posterExt = "jpg"
    static func videoURL(in bundle: Bundle = .main) -> URL? { bundle.url(forResource: videoName, withExtension: videoExt) }
    static func posterURL(in bundle: Bundle = .main) -> URL? { bundle.url(forResource: posterName, withExtension: posterExt) }
    /// The video's shape, 1920 x 1200. The stage keeps it so nothing is cropped or stretched.
    static let aspect: CGFloat = 1920.0 / 1200.0
}

/// The welcome's picture: the landing page's video, silent and looping, in a rounded frame. With Reduce Motion, or when the file is missing,
/// it shows the poster, or a plain stage when that is missing too. It makes no network call: the file is inside the app.
/// ASSUMED, not watched on a real screen: that the loop has no visible gap, and that it pauses when the window is hidden.
struct WelcomeVideo: View {
    var bundle: Bundle = .main
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Rectangle().fill(Color(nsColor: .quaternarySystemFill))
            if let poster = WelcomeMedia.posterURL(in: bundle).flatMap({ NSImage(contentsOf: $0) }) {
                Image(nsImage: poster).resizable().scaledToFill()
            }
            if !reduceMotion, let url = WelcomeMedia.videoURL(in: bundle) { LoopingPlayer(url: url) }
        }
        .aspectRatio(WelcomeMedia.aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Words.welcomeVideoLabel)
        .accessibilityAddTraits(.isImage)
    }
}

/// An `AVPlayerView` with no controls, muted, looping with `AVPlayerLooper`. The poster stays behind it until the first frame is ready.
private struct LoopingPlayer: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspectFill
        view.showsFullScreenToggleButton = false
        view.allowsPictureInPicturePlayback = false
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .advance
        context.coordinator.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        view.player = player
        context.coordinator.watch(view)
        player.play()
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        coordinator.stop()
        view.player?.pause()
        view.player = nil
    }

    /// Holds the looper (it stops looping when released) and pauses the video while the window cannot be seen, so it costs nothing hidden.
    @MainActor final class Coordinator {
        var looper: AVPlayerLooper?
        private var token: NSObjectProtocol?
        func watch(_ view: AVPlayerView) {
            token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak view] note in
                guard let view, let window = note.object as? NSWindow, window === view.window else { return }
                if window.occlusionState.contains(.visible) { view.player?.play() } else { view.player?.pause() }
            }
        }
        func stop() {
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil; looper?.disableLooping(); looper = nil
        }
        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }
}
