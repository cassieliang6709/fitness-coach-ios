import AVFoundation
import Foundation

/// The one owner of `AVAudioSession`.
///
/// A coach page has three subsystems that all need audio at the same time: the
/// realtime engine's duplex stream, dictation, and reply playback. Each used to
/// set its own category and, when it finished, call `setActive(false)` — which
/// deactivated a session the other two were still using. On a device that
/// surfaced as 音频通道无法启动 as soon as the opening line stopped speaking,
/// and nothing on the page could get audio back afterwards.
///
/// Claims are counted here instead. The category is whatever the strongest live
/// claim needs, playback never downgrades a recording route, and the session is
/// only handed back to the system when the last claim is released.
/// Not actor-isolated on purpose: the realtime engine's teardown runs off the
/// main actor, and `AVAudioSession` is safe to configure from any thread. The
/// claim table is guarded by a lock instead.
enum AudioSession {

    /// What a subsystem needs while it holds a claim, weakest first. Duplex
    /// outranks dictation because the echo-cancelled route is the one that
    /// cannot be reconstructed mid-call, and both outrank playback, which any
    /// `playAndRecord` category already covers.
    enum Need: Int, Comparable {
        case playback
        case dictation
        case duplex

        static func < (a: Need, b: Need) -> Bool { a.rawValue < b.rawValue }
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var claims: [String: Need] = [:]

    /// Takes a claim for `owner`, reconfiguring only if this raises the bar.
    /// Re-claiming under the same owner replaces that owner's previous need.
    static func claim(_ owner: String, _ need: Need) throws {
        lock.lock()
        let before = strongest
        claims[owner] = need
        let after = strongest
        lock.unlock()

        guard after != before || before == nil else { return }
        do {
            try configure(for: after ?? need)
        } catch {
            lock.lock()
            claims[owner] = nil
            lock.unlock()
            throw error
        }
    }

    /// Drops `owner`'s claim. Deactivates only when nobody is left, and steps
    /// the category back down when a stronger claim has gone away.
    static func release(_ owner: String) {
        lock.lock()
        let held = claims.removeValue(forKey: owner) != nil
        let remaining = strongest
        lock.unlock()

        guard held else { return }
        guard let remaining else {
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: [.notifyOthersOnDeactivation])
            return
        }
        try? configure(for: remaining)
    }

    /// Callers hold `lock`.
    private static var strongest: Need? { claims.values.max() }

    private static func configure(for need: Need) throws {
        let session = AVAudioSession.sharedInstance()
        switch need {
        case .playback:
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        case .dictation:
            // .measurement leaves the signal unprocessed, which is what the
            // recognizer wants. .duckOthers so workout music dips rather than
            // stopping.
            try session.setCategory(
                .playAndRecord, mode: .measurement,
                options: [.duckOthers, .defaultToSpeaker])
        case .duplex:
            // The simulator's `voiceChat` I/O unit can expose a zero-Hz input
            // even after microphone permission is granted, so it keeps the
            // stable regular route; a device gets the echo-cancelled one.
            #if targetEnvironment(simulator)
            try session.setCategory(
                .playAndRecord, mode: .default, options: [.defaultToSpeaker])
            #else
            try session.setCategory(
                .playAndRecord, mode: .voiceChat,
                options: [.defaultToSpeaker, .allowBluetooth])
            try session.setPreferredSampleRate(RealtimeWire.sampleRate)
            #endif
        }
        try session.setActive(true, options: [])
    }
}

/// Plays one MiniMax-generated coach reply and restores the user's previous
/// audio after it finishes. The player owns no API credentials or text logic.
@MainActor
final class CoachSpeechPlayer {
    enum Failure: LocalizedError {
        case invalidAudio
        case playbackUnavailable

        var errorDescription: String? {
            switch self {
            case .invalidAudio: return "MiniMax 返回的语音无法播放"
            case .playbackUnavailable: return "语音播放无法启动"
            }
        }
    }

    private var player: AVAudioPlayer?

    var isPlaying: Bool { player?.isPlaying == true }

    func play(_ data: Data) async throws {
        stop()

        try AudioSession.claim(Self.claimID, .playback)
        let session = AVAudioSession.sharedInstance()
        let route = session.currentRoute.outputs.first?.portType.rawValue ?? "none"
        CoachLog.voice.info(
            "session: \(session.category.rawValue) → \(route) @ \(session.outputVolume)")

        let next: AVAudioPlayer
        do {
            next = try AVAudioPlayer(data: data)
        } catch {
            CoachLog.voice.error("decode failed: \(String(describing: error))")
            deactivateSession()
            throw Failure.invalidAudio
        }
        next.prepareToPlay()
        player = next

        guard next.play() else {
            CoachLog.voice.error("play() refused")
            stop()
            throw Failure.playbackUnavailable
        }
        CoachLog.voice.info("playing: \(next.duration)s vol=\(next.volume)")

        do {
            while next.isPlaying {
                try await Task.sleep(for: .milliseconds(100))
            }
            if player === next {
                player = nil
                deactivateSession()
            }
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        player?.stop()
        player = nil
        deactivateSession()
    }

    private static let claimID = "coach-speech-player"

    /// Only drops this player's claim. Whether the session actually goes back
    /// to the system is `AudioSession`'s call — the realtime engine may still
    /// be holding it.
    private func deactivateSession() {
        AudioSession.release(Self.claimID)
    }
}
