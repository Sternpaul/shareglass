import AVFoundation
import MobileVLCKit
import SwiftUI

/// Basic VLC player, streaming straight from the share.
/// Gestures, track pickers, resume and so on come in a later milestone.
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: FileItem
    let location: Location

    @StateObject private var player = PlayerModel()
    @State private var showControls = true
    @State private var dragPosition: Float?
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCSurface(player: player.player)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { toggleControls() }

            if player.isBuffering && player.errorText == nil {
                ProgressView().tint(.white).scaleEffect(1.5)
            }
            if let errorText = player.errorText {
                errorView(errorText)
            }
            if showControls {
                controls.transition(.opacity)
            }
        }
        .statusBarHidden(!showControls)
        .task { await start() }
        .onDisappear {
            player.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var controls: some View {
        VStack {
            HStack(alignment: .top) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3.weight(.semibold))
                        .padding(12)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close")
                Text(item.name)
                    .font(.headline)
                    .lineLimit(2)
                    .padding(.top, 10)
                Spacer()
            }
            Spacer()
            HStack(spacing: 48) {
                Button { player.skip(seconds: -10); scheduleHide() } label: {
                    Image(systemName: "gobackward.10").font(.title)
                }
                Button { player.togglePlay(); scheduleHide() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 44))
                }
                Button { player.skip(seconds: 10); scheduleHide() } label: {
                    Image(systemName: "goforward.10").font(.title)
                }
            }
            Spacer()
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { Double(dragPosition ?? player.position) },
                        set: { dragPosition = Float($0) }
                    ),
                    in: 0 ... 1
                ) { editing in
                    if !editing, let target = dragPosition {
                        player.seek(to: target)
                        dragPosition = nil
                        scheduleHide()
                    }
                }
                HStack {
                    Text(Formatting.duration(milliseconds: displayedTime))
                    Spacer()
                    Text(Formatting.duration(milliseconds: player.lengthMs))
                }
                .font(.caption.monospacedDigit())
            }
        }
        .padding()
        .foregroundStyle(.white)
        .tint(.white)
        .background(
            LinearGradient(colors: [.black.opacity(0.6), .clear, .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private var displayedTime: Int {
        if let dragPosition { return Int(Float(player.lengthMs) * dragPosition) }
        return player.timeMs
    }

    private func errorView(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text(text).multilineTextAlignment(.center)
            Text("Details are in Settings → Logs.").font(.caption).foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(32)
    }

    private func start() async {
        guard let session = model.session else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Log.error("Audio session: \(error.localizedDescription)")
        }
        do {
            let url = try await session.streamURL(share: location.share, path: item.path)
            let credentials = await session.credentials
            Log.info("Playing \(item.name) (\(Formatting.size(item.size))) with VLC")
            player.start(url: url, user: credentials.user, password: credentials.password, domain: credentials.domain)
            scheduleHide()
        } catch {
            player.errorText = error.localizedDescription
        }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, player.isPlaying, dragPosition == nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
    }
}

@MainActor
final class PlayerModel: ObservableObject {
    let player = VLCMediaPlayer()

    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var position: Float = 0
    @Published var timeMs = 0
    @Published var lengthMs = 0
    @Published var errorText: String?

    private var timer: Timer?
    private var fileName = ""

    func start(url: URL, user: String, password: String, domain: String) {
        fileName = url.lastPathComponent
        let media = VLCMedia(url: url)
        var options: [String: Any] = ["network-caching": 1500]
        if !user.isEmpty {
            options["smb-user"] = user
            options["smb-pwd"] = password
        }
        if !domain.isEmpty { options["smb-domain"] = domain }
        media.addOptions(options)
        player.media = media
        player.play()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
        tick()
    }

    func seek(to fraction: Float) {
        player.position = max(0, min(1, fraction))
    }

    func skip(seconds: Int32) {
        if seconds >= 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
    }

    private func tick() {
        isPlaying = player.isPlaying
        position = player.position
        timeMs = Int(player.time.intValue)
        lengthMs = Int(player.media?.length.intValue ?? 0)
        switch player.state {
        case .opening, .buffering:
            isBuffering = !player.isPlaying
        case .error:
            if errorText == nil {
                errorText = "VLC couldn't play this file."
                Log.error("VLC error while playing \(fileName)")
            }
            isBuffering = false
        default:
            isBuffering = false
        }
    }
}

/// The view VLC draws into.
struct VLCSurface: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        player.drawable = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
