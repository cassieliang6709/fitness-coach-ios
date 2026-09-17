import SwiftUI

/// A knowledge node: a few minutes of reading that ends in something to test.
///
/// Finishing it writes the hook into memory. That is the join between theory
/// and practice — without it the coach has no idea the user just read about
/// RIR, and the next session goes on exactly as it would have.
struct KnowledgeNodeView: View {
    @Environment(PathProgress.self) private var progress
    @Environment(\.workoutStore) private var store

    let articleID: String
    @Binding var path: [Route]

    private var article: KnowledgeArticle? { KnowledgeLibrary.article(id: articleID) }

    private var node: PathNode? {
        TrainingPath.nodes.first { $0.kind == .knowledge(id: articleID) }
    }

    private var isDone: Bool {
        guard let node else { return false }
        return progress.isComplete(node)
    }

    var body: some View {
        MobileAppShell {
            PageHeader(
                title: article?.title ?? "知识点",
                style: .navBar,
                onBack: { path.removeLast() }
            ) {
                EmptyView()
            }

            if let article {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(article.theme)
                            .font(.system(size: 12, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(Theme.primary)

                        Text(article.lead)
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.mainText)
                            .fixedSize(horizontal: false, vertical: true)

                        ForEach(article.sections) { section in
                            sectionCard(section)
                        }

                        hookCard(article.hook)
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 18)
                }
                .scrollIndicators(.hidden)
            } else {
                Text("这一节的内容还没写。")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, Theme.pagePadding)
                Spacer()
            }
        } bottom: {
            PrimaryButton(title: isDone ? "已完成，返回" : "读完了，记下这一条") {
                complete()
            }
        }
    }

    private func sectionCard(_ section: KnowledgeSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.heading)
                .font(Theme.cardTitle)
                .foregroundStyle(Theme.mainText)
                .fixedSize(horizontal: false, vertical: true)

            Text(section.body)
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if !section.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(section.bullets, id: \.self) { bullet in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(Theme.primary)
                                .frame(width: 5, height: 5)
                                .padding(.top, 7)
                            Text(bullet)
                                .font(Theme.body)
                                .foregroundStyle(Theme.mainText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func hookCard(_ hook: KnowledgeHook) -> some View {
        MemoryNoteCard(
            title: "下次训练时试试",
            message: hook.prompt,
            showsMascot: true
        )
    }

    private func complete() {
        if let article, let node, !isDone {
            // The hook is written as an instruction to the coach, because the
            // coach is the only reader that can act on it.
            store?.upsertMemory(
                id: article.hook.memoryID,
                category: .preference,
                text: article.hook.memoryText,
                sourceSessionID: nil
            )
            progress.markComplete(node.id)
        }
        path.removeLast()
    }
}
