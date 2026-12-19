import AVFoundation
import AVKit
import SwiftUI

struct VideoPlayerScreen: View {
    let url: URL
    @State private var player: AVPlayer

    init(url: URL) {
        self.url = url
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        VideoPlayer(player: player)
            .background(Color.black)
            .onAppear {
                player.play()
            }
            .onDisappear {
                player.pause()
            }
    }
}

final class AudioPlayerModel: ObservableObject {
    let player: AVPlayer
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isScrubbing = false

    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?

    init(url: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            if !self.isScrubbing {
                let seconds = time.seconds
                if seconds.isFinite { self.currentTime = max(0, seconds) }
            }
            if let itemDuration = self.player.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
        }
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                if item.status == .readyToPlay {
                    let seconds = item.duration.seconds
                    if seconds.isFinite, seconds > 0 {
                        self?.duration = seconds
                    }
                }
            }
        }
    }

    func togglePlay() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0, currentTime >= duration - 0.15 {
                currentTime = 0
                player.seek(to: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    func skip(_ delta: Double) {
        let target = max(0, min(duration > 0 ? duration : .greatestFiniteMagnitude, currentTime + delta))
        currentTime = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    deinit {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
    }
}

struct AudioPlayerScreen: View {
    let url: URL
    @StateObject private var model: AudioPlayerModel

    init(url: URL) {
        self.url = url
        _model = StateObject(wrappedValue: AudioPlayerModel(url: url))
    }

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.95, green: 0.28, blue: 0.46), Color(red: 0.55, green: 0.30, blue: 0.90)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 170, height: 170)
                    .shadow(color: Color.black.opacity(0.25), radius: 18, x: 0, y: 10)
                Image(systemName: "music.note")
                    .font(.system(size: 66, weight: .semibold))
                    .foregroundColor(.white)
            }

            Text(url.lastPathComponent)
                .font(.headline.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            VStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { model.currentTime },
                        set: { model.seek(to: $0) }
                    ),
                    in: 0...max(model.duration, 1),
                    onEditingChanged: { editing in
                        model.isScrubbing = editing
                    }
                )
                .tint(Color(red: 0.95, green: 0.28, blue: 0.46))

                HStack {
                    Text(Self.timeText(model.currentTime))
                    Spacer()
                    Text(Self.timeText(model.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 28)

            HStack(spacing: 36) {
                Button {
                    model.skip(-15)
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)

                Button {
                    model.togglePlay()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 78, weight: .regular))
                        .foregroundColor(Color(red: 0.95, green: 0.28, blue: 0.46))
                }
                .buttonStyle(.plain)

                Button {
                    model.skip(15)
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .onDisappear {
            model.player.pause()
            model.isPlaying = false
        }
    }

    static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", minutes, secs)
    }
}
