import SwiftUI

/// A rest node.
///
/// The screen is almost empty on purpose. Everything a rest day could be
/// filled with — a stretch routine, a "light activity" suggestion, a nudge
/// toward a third session — turns rest back into a task, and the point of
/// having this node at all is that the streak survives a day when the user
/// does nothing. Confirming is the whole interaction.
struct RestNodeView: View {
    @Environment(PathProgress.self) private var progress

    let nodeID: String
    @Binding var path: [Route]

    private var node: PathNode? { TrainingPath.node(id: nodeID) }
    private var isDone: Bool {
        guard let node else { return false }
        return progress.isComplete(node)
    }

    var body: some View {
        MobileAppShell {
            PageHeader(title: "留白", style: .navBar, onBack: { path.removeLast() }) {
                EmptyView()
            }

            VStack(spacing: 18) {
                Spacer(minLength: 0)

                Mascot(pose: .drink, size: 150)

                VStack(spacing: 8) {
                    Text("今天不练")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Theme.mainText)

                    Text(node?.detail ?? "确认一下就好。")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    row("肌肉是在不练的时候长的，不是在练的时候。")
                    row("连胜不会因为今天休息而断。")
                    row("想加一次训练就去练，不加也不扣。")
                }
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.pagePadding)
        } bottom: {
            PrimaryButton(title: isDone ? "返回路径" : "今天就到这里") {
                if let node, !isDone { progress.markComplete(node.id) }
                path.removeLast()
            }
        }
    }

    private func row(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.primary)
                .padding(.top, 2)
            Text(text)
                .font(Theme.body)
                .foregroundStyle(Theme.mainText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
