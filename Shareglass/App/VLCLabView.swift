import MobileVLCKit
import SwiftUI

/// Plays any URL VLC understands, e.g. smb://user:password@192.168.1.10/media/movie.mkv
struct VLCLabView: View {
    @AppStorage("lab.mediaURL") private var urlString = ""
    @State private var playingURL: URL?

    var body: some View {
        VStack(spacing: 12) {
            TextField("smb://user:pass@host/share/file.mkv", text: $urlString)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Play") {
                playingURL = URL(string: urlString.trimmingCharacters(in: .whitespaces))
            }
            .buttonStyle(.borderedProminent)
            .disabled(URL(string: urlString) == nil)

            if let playingURL {
                VLCPlayerRepresentable(url: playingURL)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(.black)
            }
            Spacer()
        }
        .padding()
        .navigationTitle("VLC test")
    }
}

/// Minimal VLC surface. The real player (controls, tracks, gestures) comes in milestone 2.
struct VLCPlayerRepresentable: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        context.coordinator.player.drawable = view
        context.coordinator.play(url)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.play(url)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.player.stop()
    }

    final class Coordinator {
        let player = VLCMediaPlayer()
        private var currentURL: URL?

        func play(_ url: URL) {
            guard url != currentURL else { return }
            currentURL = url
            player.stop()
            player.media = VLCMedia(url: url)
            player.play()
        }
    }
}
