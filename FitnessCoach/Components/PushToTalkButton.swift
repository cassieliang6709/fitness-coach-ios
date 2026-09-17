import SwiftUI
import UIKit

/// Press and hold to talk, release to send, slide up to cancel.
///
/// The finger marks both ends of the turn, which is the whole point: a tapped
/// mic has to infer from silence when the user is done, and that inference is
/// what cut people off mid-thought. Holding removes the guess entirely.
///
/// Written as a modifier rather than living inside the dial so the size of the
/// target is the caller's decision. It used to be the dial's: on the coach
/// pages a 96pt circle was the only thing that answered a press, and on the
/// home bar it shrinks to a 44pt tap target — a small object to find without
/// looking, which is exactly the situation this control exists for.
private struct HoldToTalk: ViewModifier {
    @Bindable var thread: CoachThread

    /// How far the finger has to travel up before releasing discards the turn.
    private let cancelDistance: CGFloat = 60

    private var holding: Bool { thread.isHolding }
    private var willCancel: Bool { thread.isCancelingHold }

    func body(content: Content) -> some View {
        content
            .gesture(
                // `minimumDistance: 0` is what makes `onChanged` fire on touch
                // down rather than on the first movement.
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !holding { press() }
                        let shouldCancel = value.translation.height < -cancelDistance
                        if shouldCancel != willCancel {
                            thread.isCancelingHold = shouldCancel
                            Haptics.play(shouldCancel ? .warning : .light)
                        }
                    }
                    .onEnded { _ in release() }
            )
            // A raw gesture carries no button trait, so without this the
            // control disappears from VoiceOver's button rotor entirely.
            // Label kept as the old one so assistive tech — and the UI tests
            // that query it — still find it; the gesture is in the hint.
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("开始语音")
            .accessibilityHint("按住录音，松开发送，上滑取消")
            // Deliberately not `.disabled` while the coach replies: disabling a
            // view mid-gesture cancels the gesture, and the press is already a
            // no-op in that state. The surface dims instead.
            .opacity(thread.isBusy && !holding ? 0.45 : 1)
    }

    private func press() {
        thread.isHolding = true
        thread.isCancelingHold = false
        Haptics.play(.light)
        thread.beginHold()
    }

    private func release() {
        let discard = willCancel
        // A press that ended before the permission dialog was answered has no
        // recording to end, but the flags still have to come down.
        thread.isHolding = false
        thread.isCancelingHold = false

        if discard {
            thread.cancelHold()
        } else {
            Haptics.play(.success)
            thread.endHold()
        }
    }
}

extension View {
    /// Makes this whole view the push-to-talk target.
    func holdToTalk(_ thread: CoachThread) -> some View {
        modifier(HoldToTalk(thread: thread))
    }
}

/// The hold button beside the message field.
///
/// Its frame is a constant. Everything that reacts to the press — fill, glyph,
/// the ring that grows outside it — is drawn inside a fixed 48pt box, because
/// a view that resizes under a finger loses the drag that is holding it. The
/// earlier full-width bar animated its own fill and sat under a status line
/// that appeared on touch down, and between them the gesture restarted over
/// and over: holding read as stuttering rather than recording.
///
/// The touch area is deliberately larger than the paint: `contentShape` covers
/// the whole box including the padding, so the reachable target is 64pt while
/// the button still looks like a button.
struct HoldToTalkButton: View {
    @Bindable var thread: CoachThread

    private var holding: Bool { thread.isHolding }
    private var willCancel: Bool { thread.isCancelingHold }
    private var tint: Color { willCancel ? Theme.warning : Theme.primary }

    var body: some View {
        ZStack {
            Circle()
                .fill(holding ? tint : tint.opacity(0.12))
                .frame(width: 48, height: 48)

            Image(systemName: glyph)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(holding ? .white : tint)
        }
        .frame(width: 64, height: 64)
        .contentShape(Rectangle())
        .holdToTalk(thread)
    }

    private var glyph: String {
        if willCancel { return "xmark" }
        return holding ? "mic.fill" : "waveform"
    }
}

/// The release-to-send overlay, shown over the page while a finger is down.
///
/// Feedback has to go somewhere that is not the bar: anything added inside the
/// bar moves the button. Floating it above leaves the layout untouched.
struct HoldToTalkOverlay: View {
    let willCancel: Bool

    var body: some View {
        Text(willCancel ? "松开取消" : "松开发送 · 上滑取消")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .background(
                Capsule(style: .continuous)
                    .fill(willCancel ? Theme.warning : Theme.primary)
            )
            .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
            .transition(.opacity)
    }
}

enum Haptics {
    enum Kind { case light, warning, success }

    static func play(_ kind: Kind) {
        switch kind {
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
