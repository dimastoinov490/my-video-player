import SwiftUI
import AVKit

/// Системный плеер iPhone (AVPlayerViewController) с обычными кнопками Apple.
struct PlayerView: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PlayerPresenter(item: item, onClose: { dismiss() })
            .ignoresSafeArea()
            .background(Color.black)
            .preferredColorScheme(.dark)
            .statusBarHidden(true)
    }
}

private struct PlayerPresenter: UIViewControllerRepresentable {
    let item: MediaItem
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> PlayerHostController {
        let vc = PlayerHostController()
        vc.item = item
        vc.onClose = onClose
        return vc
    }

    func updateUIViewController(_ uiViewController: PlayerHostController, context: Context) {
        uiViewController.onClose = onClose
    }
}

final class PlayerHostController: UIViewController {
    var item: MediaItem?
    var onClose: (() -> Void)?
    private var player: AVPlayer?
    private var started = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started, let item = item else { return }
        started = true
        let p = AVPlayer(url: item.url)
        player = p
        let pvc = NexoraPlayerViewController()
        pvc.player = p
        pvc.modalPresentationStyle = .fullScreen
        pvc.onClose = { [weak self] in
            self?.player?.pause()
            self?.player = nil
            self?.onClose?()
        }
        present(pvc, animated: true) {
            p.play()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        player?.pause()
    }
}

final class NexoraPlayerViewController: AVPlayerViewController {
    var onClose: (() -> Void)?
    private var closed = false

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !closed && (isBeingDismissed || presentingViewController == nil) {
            closed = true
            onClose?()
        }
    }
}
