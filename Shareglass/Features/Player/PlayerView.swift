import MobileVLCKit
import SwiftUI

/// A video or audio file inside the gallery. Plays while it is the current page.
struct VideoPage: View {
    @Environment(AppModel.self) private var model
    let item: FileItem
    let index: Int
    let location: Location
    let state: GalleryState

    @StateObject private var player = PlayerModel()
    @State private var hideTask: Task<Void, Never>?
    @State private var skipHint: String?
    @State private var zoom = ZoomController()
    @State private var isZoomed = false

    private var isCurrent: Bool { state.isCurrent(index) }
    private var chromeVisible: Bool { state.chromeVisible }

    var body: some View {
        ZStack {
            Color.black
            // Taps, double taps and pinch are handled by the zoom view (UIKit), because
            // VLC's video view would swallow SwiftUI taps.
            ZoomableView(
                content: player.surface,
                aspect: player.videoSize == .zero ? nil : player.videoSize,
                controller: zoom,
                onSingleTap: toggleChrome,
                onDoubleTap: { point, width in
                    skip(point.x < width / 2 ? -10 : 10)
                    return true
                },
                onZoomBegan: { state.hideChrome() },
                onZoomChanged: zoomChanged
            )

            Group {
                if item.kind == .audio {
                    Image(systemName: "music.note")
                        .font(.system(size: 96))
                        .foregroundStyle(.white.opacity(0.3))
                }
                if player.isBuffering && player.errorText == nil && isCurrent {
                    ProgressView().tint(.white).scaleEffect(1.5)
                }
                if let errorText = player.errorText {
                    errorView(errorText)
                }
                if let skipHint {
                    Text(skipHint)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)

            // Only the buttons and the scrub bar take touches; a tap anywhere else
            // falls through to the zoom view and hides the controls.
            if chromeVisible && isCurrent {
                controls.transition(.opacity)
            }
        }
        .onAppear { if isCurrent { Task { await start() } } }
        .onChange(of: isCurrent) {
            if isCurrent {
                Task { await start() }
            } else {
                zoom.reset()
                player.stop()
            }
        }
        .onDisappear { player.stop() }
    }

    // MARK: Controls

    private var controls: some View {
        VStack {
            Spacer()
            HStack(spacing: 48) {
                Button { skip(-10) } label: { Image(systemName: "gobackward.10").font(.title) }
                Button { player.togglePlay(); scheduleHide() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 44))
                }
                Button { skip(10) } label: { Image(systemName: "goforward.10").font(.title) }
            }
            Spacer()
            ScrubBar(
                position: player.position,
                lengthMs: player.lengthMs,
                timeMs: player.timeMs,
                onScrubbing: { scrubbing in
                    state.setScrubbing(scrubbing)
                    if scrubbing { hideTask?.cancel() } else { scheduleHide() }
                },
                onSeek: { player.seek(to: $0) }
            )
            HStack(spacing: 20) {
                Spacer()
                if !player.audioTracks.isEmpty || !player.subtitleTracks.isEmpty {
                    tracksMenu
                }
                speedMenu
                if item.kind.isVideo {
                    Button {
                        zoom.toggleFill()
                        scheduleHide()
                    } label: {
                        Image(systemName: isZoomed
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right")
                    }
                    .accessibilityLabel(isZoomed ? "Fit to screen" : "Fill screen")
                }
            }
            .font(.title3)
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
        .foregroundStyle(.white)
        .tint(.white)
        .background(
            LinearGradient(colors: [.clear, .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        )
    }

    private var tracksMenu: some View {
        Menu {
            if player.audioTracks.count > 1 {
                Picker("Audio", selection: Binding(get: { player.currentAudio }, set: { player.selectAudio($0) })) {
                    ForEach(player.audioTracks) { Text($0.name).tag($0.id) }
                }
            }
            Picker("Subtitles", selection: Binding(get: { player.currentSubtitle }, set: { player.selectSubtitle($0) })) {
                Text("Off").tag(Int32(-1))
                ForEach(player.subtitleTracks) { Text($0.name).tag($0.id) }
            }
        } label: {
            Image(systemName: "captions.bubble")
        }
        .accessibilityLabel("Audio and subtitles")
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                    Text(rate == 1 ? "Normal" : "\(rate.formatted())×").tag(rate)
                }
            }
        } label: {
            Image(systemName: "gauge.with.dots.needle.67percent")
        }
        .accessibilityLabel("Playback speed")
    }

    private func errorView(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text(text).multilineTextAlignment(.center)
            Text("Details are in Settings → Logs.").font(.caption).foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .padding(32)
    }

    // MARK: Actions

    private func start() async {
        guard !player.hasStarted, let session = model.session else { return }
        player.hasStarted = true
        do {
            let url = try await session.streamURL(share: location.share, path: item.path)
            let credentials = await session.credentials
            guard isCurrent else {
                player.hasStarted = false
                return
            }
            Log.info("Playing \(item.name) (\(Formatting.size(item.size))) with VLC")
            player.start(url: url, user: credentials.user, password: credentials.password, domain: credentials.domain)
            scheduleHide()
        } catch {
            player.errorText = error.localizedDescription
        }
    }

    private func skip(_ seconds: Int32) {
        player.skip(seconds: seconds)
        withAnimation(.easeOut(duration: 0.15)) { skipHint = seconds > 0 ? "+\(seconds) s" : "\(seconds) s" }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeIn(duration: 0.3)) { skipHint = nil }
        }
        scheduleHide()
    }

    private func zoomChanged(_ zoomed: Bool) {
        isZoomed = zoomed
        state.setZoomed(zoomed)
    }

    private func toggleChrome() {
        state.toggleChrome()
        if state.chromeVisible { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, isCurrent, player.isPlaying, item.kind.isVideo else { return }
            state.hideChrome()
        }
    }
}

/// Seek bar. Uses its own drag gesture so scrubbing never swipes to the next page.
struct ScrubBar: View {
    let position: Float
    let lengthMs: Int
    let timeMs: Int
    let onScrubbing: (Bool) -> Void
    let onSeek: (Float) -> Void

    @State private var dragFraction: Float?

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geometry in
                let fraction = CGFloat(dragFraction ?? position)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.3)).frame(height: 4)
                    Capsule().fill(.white).frame(width: max(0, geometry.size.width * fraction), height: 4)
                    Circle()
                        .fill(.white)
                        .frame(width: dragFraction == nil ? 14 : 22)
                        .offset(x: geometry.size.width * fraction - (dragFraction == nil ? 7 : 11))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragFraction == nil { onScrubbing(true) }
                            dragFraction = Float(min(max(value.location.x / max(geometry.size.width, 1), 0), 1))
                        }
                        .onEnded { _ in
                            if let dragFraction { onSeek(dragFraction) }
                            dragFraction = nil
                            onScrubbing(false)
                        }
                )
            }
            .frame(height: 32)
            HStack {
                Text(Formatting.duration(milliseconds: dragFraction.map { Int(Float(lengthMs) * $0) } ?? timeMs))
                Spacer()
                Text(Formatting.duration(milliseconds: lengthMs))
            }
            .font(.caption.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(Formatting.duration(milliseconds: timeMs))
    }
}

@MainActor
final class PlayerModel: ObservableObject {
    struct Track: Identifiable, Hashable {
        let id: Int32
        let name: String
    }

    let player = VLCMediaPlayer()
    /// What the zoom view shows. VLC draws into `drawable` inside it, because VLC adds a
    /// tap recognizer to the drawable's parent; this parent takes no touches, so taps
    /// reach our own controls.
    let surface: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        return view
    }()
    private let drawable: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return view
    }()

    var hasStarted = false
    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var position: Float = 0
    @Published var timeMs = 0
    @Published var lengthMs = 0
    @Published var errorText: String?
    @Published var audioTracks: [Track] = []
    @Published var subtitleTracks: [Track] = []
    @Published var currentAudio: Int32 = -1
    @Published var currentSubtitle: Int32 = -1
    @Published var rate: Float = 1
    @Published var videoSize: CGSize = .zero

    private var timer: Timer?
    private var fileName = ""

    init() {
        drawable.frame = surface.bounds
        surface.addSubview(drawable)
        player.drawable = drawable
    }

    func start(url: URL, user: String, password: String, domain: String) {
        fileName = url.lastPathComponent
        errorText = nil
        isBuffering = true
        let media = VLCMedia(url: url)
        // VLC's own tap handling (for DVD menus) would take the taps meant for our controls.
        media.addOption(":no-mouse-events")
        var options: [String: Any] = ["network-caching": 1500]
        if !user.isEmpty {
            options["smb-user"] = user
            options["smb-pwd"] = password
        }
        if !domain.isEmpty { options["smb-domain"] = domain }
        media.addOptions(options)
        player.media = media
        player.play()
        if rate != 1 { player.rate = rate }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if hasStarted { player.stop() }
        hasStarted = false
        isPlaying = false
        position = 0
        timeMs = 0
        audioTracks = []
        subtitleTracks = []
    }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
        tick()
    }

    func seek(to fraction: Float) {
        player.position = max(0, min(1, fraction))
        position = fraction
    }

    func skip(seconds: Int32) {
        if seconds >= 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
    }

    func selectAudio(_ id: Int32) {
        player.currentAudioTrackIndex = id
        currentAudio = id
    }

    func selectSubtitle(_ id: Int32) {
        player.currentVideoSubTitleIndex = id
        currentSubtitle = id
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player.rate = newRate
    }

    private func tick() {
        isPlaying = player.isPlaying
        position = player.position
        timeMs = Int(player.time.intValue)
        lengthMs = Int(player.media?.length.intValue ?? 0)
        let size = player.videoSize
        if size != videoSize, size.width > 0 { videoSize = size }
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
        refreshTracks()
    }

    private func refreshTracks() {
        let audio = Self.tracks(names: player.audioTrackNames, ids: player.audioTrackIndexes)
        if audio != audioTracks { audioTracks = audio }
        let subtitles = Self.tracks(names: player.videoSubTitlesNames, ids: player.videoSubTitlesIndexes)
        if subtitles != subtitleTracks { subtitleTracks = subtitles }
        let audioIndex = player.currentAudioTrackIndex
        if audioIndex != currentAudio { currentAudio = audioIndex }
        let subtitleIndex = player.currentVideoSubTitleIndex
        if subtitleIndex != currentSubtitle { currentSubtitle = subtitleIndex }
    }

    /// VLC lists "Disable" as id -1; the menu has its own "Off" instead.
    private static func tracks(names: [Any], ids: [Any]) -> [Track] {
        zip(ids, names).compactMap { id, name in
            guard let number = id as? NSNumber, number.int32Value >= 0 else { return nil }
            return Track(id: number.int32Value, name: (name as? String) ?? "Track \(number.int32Value)")
        }
    }
}
