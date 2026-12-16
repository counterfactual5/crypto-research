# orchestration.md — 边界：回答 wave 波次与 READY 包怎么派；不回答：各阶段公式细节（见 valuation 等）

本层告诉驱动者当前波次哪些包可并行；阶段机与账本脚本仍经 `crypto_research_ctl.sh`。

## 分层

| 层 | 目录 | 职责 |
|---|---|---|
| 编排 | `scripts/wave/`、`references/waves/` | `wave <运行>` → READY 包；任务包给 worker |
| 阶段机 | `scripts/{scope,market,…}/` | 取数、登记、闸门 |
| 账本 | `scripts/ledger/` | 唯一写者 |

## 波次

| WAVE | READY（可并行） | 依赖 |
|---|---|---|
| 0 | `W0_scope` | — |
| 1 | `W1_market` ∥ `W1_fundamentals` ∥ `W1_supply_claims` ∥ `W1_value_capture` ∥ `W1_peer_shortlist` | 范围 done |
| thesis | `W_thesis_verify` 或 `W_thesis_register` | 行情+基本面 done |
| 2 | `W2_peer_add` ∥ `W2_valuation` | 论点 done |
| 3 | `W3_risk` ∥ `W3_report_draft` | 估值 done |
| 4 | `W4_report` | 风险 done |
| done | — | 报告 done |

同业短名单只选题；`peer add` 才薄取数。不对竞品跑完整投研。

## 驱动者

1. 用户激活本 skill 后，由驱动者执行 ctl；`init` 后主循环为 `wave`。
2. 读每个 `PACKET:` 对应的 `references/waves/<id>.md`；本波 READY 同一轮派齐（可并行则并行），汇合后再 `wave`，直到 `WAVE: done`。
3. Worker 只经 `crypto_research_ctl.sh` 写账本，不手改 `*.tsv`。

## 命令

```bash
bash scripts/crypto_research_ctl.sh wave <运行编号>
```

只读。输出含 `WAVE:`、`READY:`、`PACKET:`、`HINT:`、`NOTE:`。
