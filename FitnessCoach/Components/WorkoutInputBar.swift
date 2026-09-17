import SwiftUI

/// The bottom control cluster for every coaching surface.
///
/// One component rather than two. The home page had its own copy — same error
/// banner, same status line, same text field and send button, assembled
/// differently — so a change to how the coach is talked to landed on one
/// screen and not the other. Widening the push-to-talk target was exactly such
/// a change.
///
/// Laid out after 豆包: one tappable field that says it takes either, and a
/// dedicated hold button beside it. No mode switch — an earlier attempt made
/// voice and keyboard exclusive, which hid whichever one the user wanted next
/// behind a tap.
///
/// **Nothing in here may change size while a finger is down.** A `DragGesture`
/// tracks a view, and a view that is re-laid-out mid-press loses the gesture
/// and immediately starts a new one, which is what made holding stutter
/// instead of recording: the status line used to appear above the row on touch
/// down and shove the row upward, out from under the finger. The status area
/// now reserves its height, and the hold button only ever changes colour.
struct CoachInputBar: View {
    @Bindable var thread: CoachThread
    /// The trailing action. Nil on home, which has no workout to end.
    var onEnd: (() -> Void)?

    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    /// Two lines of transcript plus the state label, always reserved.
    private let statusHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 8) {
            if let error = thread.lastError {
                CoachErrorBanner(
                    message: error,
                    onRetry: thread.canRetryLastTurn ? { thread.retryLastTurn() } : nil,
                    onDismiss: { thread.dismissError() }
                )
            }

            status
                .frame(height: statusHeight)
                .frame(maxWidth: .infinity)

            inputRow
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.background)
        .overlay(alignment: .top) {
            Divider().overlay(Theme.border)
        }
        // An overlay takes no part in layout, which is the only reason the
        // hold hint can appear on touch down without moving the button that
        // the finger is currently holding.
        .overlay(alignment: .top) {
            if thread.isHolding {
                HoldToTalkOverlay(willCancel: thread.isCancelingHold)
                    .offset(y: -52)
            }
        }
        // Only the banner animates. Animating on `isHolding` or `voiceState`
        // meant animating the frame under the finger, and an animating frame
        // drops the gesture the same way a re-layout does.
        .animation(.easeInOut(duration: 0.2), value: thread.lastError)
    }

    // MARK: - Status

    /// What the mic is doing, above the controls.
    ///
    /// The live transcript is the part that matters: without it the user cannot
    /// tell whether anything was heard, which reads as a broken button. The
    /// hold wording lives on the button being pressed, not up here.
    @ViewBuilder
    private var status: some View {
        VStack(spacing: 2) {
            if let notice = thread.voiceNotice {
                Text(notice)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryText)
            } else if let label = thread.voiceState.label, !thread.isHolding {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primary)
            }

            if !thread.partialTranscript.isEmpty {
                Text(thread.partialTranscript)
                    .font(Theme.body)
                    .foregroundStyle(Theme.mainText)
                    .lineLimit(2)
            }
        }
        .multilineTextAlignment(.center)
    }

    // MARK: - Input row

    /// Field and hold button, both always present.
    private var inputRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("发消息或按住说话…", text: $draft)
                    .font(Theme.body)
                    .focused($fieldFocused)
                    .submitLabel(.send)
                    .onSubmit(submit)

                if canSend {
                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.primary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("workout-send-button")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(Capsule(style: .continuous).fill(Theme.surface))
            .overlay(Capsule(style: .continuous).strokeBorder(Theme.border, lineWidth: 1))

            HoldToTalkButton(thread: thread)

            if let onEnd {
                IconButton(
                    symbol: "xmark",
                    tint: Theme.secondaryText,
                    background: Theme.surface,
                    action: onEnd
                )
                .accessibilityLabel("结束训练")
            }
        }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !thread.isBusy
    }

    private func submit() {
        guard canSend else { return }
        thread.send(text: draft)
        draft = ""
    }
}
