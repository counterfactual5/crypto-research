# 调研笔记

三份读笔记，2026-12-08 由三个只读的子代理分别写就，是这次设计的依据。它们是对原文的转述与压缩，带行号指针；与原文冲突时以原文为准，拿不准就按指针回读原文。traditional-finance-methods.md 第 10 节与 crypto-prior-art.md 第 9 节标了「推断」，那里是写笔记者的判断，不是原文的规矩。

| 笔记 | 读了什么 | 用在哪 |
|---|---|---|
| [pipeline-design-patterns.md](pipeline-design-patterns.md) | 多阶段 skill 的现行实现：流水线怎么分层、账本与闸门怎么写 | `docs/design/pipeline.md` 第 1–3 节、`AGENTS.md` 的结构约定 |
| [traditional-finance-methods.md](traditional-finance-methods.md) | ZCode 官方金融插件 write-research、read-macro、watch-positions、pick-funds、assess-credit、vet-companies、model-deals 的 SKILL.md 与 agents 文件 | `docs/design/pipeline.md` 第 6–9、11 节 |
| [crypto-prior-art.md](crypto-prior-art.md) | 相关开源实现的源码与说明 | 取数底座、触发词边界、`docs/design/data-sources.md` |

原文的位置：

- 多阶段 skill 的源码位置：见笔记开头。
- 金融插件：ZCode 自带的官方金融插件目录（按插件名与版本号分目录）。
- 加密 skill 源码：本机只装了本 skill；其余几个的源码位置记在笔记里，不在本机。
