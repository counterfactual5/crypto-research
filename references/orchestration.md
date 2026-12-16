# orchestration.md — 边界：回答 wave 波次与 READY 包怎么派；不回答：完整流水线公式（本地 docs/design，不随仓库发布）

对照一套编排 skill 的「拆任务 → 并行派工 → 汇合再进闸」。本仓库**阶段机与账本脚本不变**；本层只告诉驱动者**当前波次哪些包可并行**。

## 分层

| 层 | 目录 | 职责 |
|---|---|---|
| 编排 | `scripts/wave/`、`references/waves/` | `wave <运行>` → READY 包；任务包给 subagent |
| 阶段机 | `scripts/{scope,market,…}/` | 取数、登记、闸门（经 `ctl`） |
| 账本 | `scripts/ledger/` | 唯一写者 |

## 波次

| WAVE | READY（可并行） | 依赖 |
|---|---|---|
| 0 | `W0_scope` | — |
| 1 | `W1_market` ∥ `W1_fundamentals` ∥ `W1_supply_claims` ∥ `W1_value_capture` ∥ `W1_peer_shortlist` | 范围 done |
| thesis | `W_thesis_verify` 或 `W_thesis_register`（串行；research 内可两票） | 行情+基本面 done |
| 2 | `W2_peer_add` ∥ `W2_valuation` | 论点 done |
| 3 | `W3_risk` ∥ `W3_report_draft`（起草；闸门仍串） | 估值 done |
| 4 | `W4_report` | 风险 done |
| done | — | 报告 done |

同业 **E** 绝不对竞品跑 A–G。`W1_peer_shortlist` 只选题；`W2_peer_add` 才薄取数。

## 驱动者纪律

1. 优先 `wave <运行编号>`，对每个 `PACKET:` 读 `references/waves/<id>.md`，**一次响应里并行派** READY 包（宿主允许时）。
2. Worker **只**经 `crypto_research_ctl.sh` 写账本；禁止手改 `*.tsv`。
3. 本波 READY 都做完后再 `wave`；不要跳波。
4. `next` 仍可用（单条提示）；要并行编排用 `wave`。

## 命令

```bash
bash scripts/crypto_research_ctl.sh wave <运行编号>
```

只读，不改封条内容以外的状态（不写账本）。输出含 `WAVE:`、`READY:`、`PACKET:`、`HINT:`、`NOTE:`。
