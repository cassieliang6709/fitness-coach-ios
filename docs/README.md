# 文档索引

最后整理：2026-09-16

## 先看这三份

| 文件 | 是什么 | 更新 |
| --- | --- | --- |
| [ui-mockup.html](ui-mockup.html) | **UI 图**。8 个屏幕，几乎没有文字 | 2026-09-16 |
| [product-audit.html](product-audit.html) | **产品审计**。4 个 tab → 2 个，以及更该修的三件事 | 2026-09-03 |
| [architecture.html](architecture.html) | **技术文档**。架构、数据、记忆管线、后端、构建测试、技术债 | 2026-09-03 |

HTML 直接在浏览器打开：

```bash
open docs/ui-mockup.html
```

## 其余当前文档

| 文件 | 是什么 |
| --- | --- |
| [user-journey.html](user-journey.html) | 产品原型：新用户流程设计（文字较多，UI 看上面那份） |
| [course/vance-lab-course-v2.md](course/vance-lab-course-v2.md) | 第 0 单元七节课的完整文案。代码里的 `LabCourse.swift` 对应它 |
| [guides/product-build-workflow.md](guides/product-build-workflow.md) | 从产品想法到可验证代码的工作方法 |
| [guides/ios-signing-and-device-testing.md](guides/ios-signing-and-device-testing.md) | 签名与真机测试 |
| [guides/iphone-mac-connection-troubleshooting.md](guides/iphone-mac-connection-troubleshooting.md) | iPhone 连 Mac 的排障 |
| [references/](references/) | 视觉参考图 |

## 归档

`archive/` 里每份开头都有一条状态说明，写清楚它为什么过期、被谁取代。**不要按归档里的文档实现。**

| 文件 | 为什么归档 |
| --- | --- |
| [2026-08-25-vance-lab-course-v1.md](archive/2026-08-25-vance-lab-course-v1.md) | 被 v2 取代 |
| [2026-08-25-agent-harness-rl-spec.md](archive/2026-08-25-agent-harness-rl-spec.md) | 产品部分被取代，harness/RL 部分从未实现 |
| [2026-08-25-design-qa.md](archive/2026-08-25-design-qa.md) | 对的是已删除的 Lab 主页 |
| [2026-08-05-production-backend-handoff.md](archive/2026-08-05-production-backend-handoff.md) | 队友的 ECS 后端，本仓库已改用自己的 Worker |
| [2026-08-05-realtime-deepseek-handoff.md](archive/2026-08-05-realtime-deepseek-handoff.md) | 指向另一个 checkout 和旧 PR |

## 不在 docs/ 里，但容易混

`Vance_Coach_Gateway_Handoff_20260802/` 在仓库根目录，是**队友那套 ECS 后端的交接包**（含可运行的 `.mjs` 代码），和本仓库的 Cloudflare Worker 是两套东西。没动它，因为里面有代码不只是文档。
