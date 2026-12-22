# orchestration.md — 边界：回答 wave 波次与 READY 包怎么派；不回答：各阶段公式细节（见 valuation 等）

本层告诉驱动者当前波次有哪些 READY 包；阶段机与账本脚本仍经 `crypto_research_ctl.sh`。

## 分层

| 层 | 目录 | 职责 |
|---|---|---|
| 编排 | `scripts/wave/`、`references/waves/` | `wave <运行>` → READY 包；任务包给 worker |
| 阶段机 | `scripts/{scope,market,…}/` | 取数、登记、闸门 |
| 账本 | `scripts/ledger/` | 唯一写者 |

## 波次

| WAVE | READY（同波各开一个 worker） | 依赖 |
|---|---|---|
| 0 | `W0_scope` | — |
| 1 | `W1_market` ∥ `W1_fundamentals` ∥ `W1_supply_claims` ∥ `W1_value_capture` ∥ `W1_peer_shortlist` | 范围 done |
| thesis | `W_thesis_verify` 或 `W_thesis_register` | 行情+基本面 done |
| 2 | `W2_peer_add` ∥ `W2_valuation` | 论点 done |
| 3 | `W3_risk` ∥ `W3_report_draft` | 估值 done |
| 4 | `W4_report` | 风险 done |
| done | — | 报告 done |

同业短名单只选题；`peer add` 才薄取数。不对竞品跑完整投研。

## 派工

1. 用户激活本 skill 后，由驱动者执行 ctl；`init` 后主循环为 `wave`。
2. 每个 `PACKET:` 对应 `references/waves/<id>.md`，一包一个 worker。同一轮把本波 READY 全部派出：宿主能发起并行 worker（Task / Agent 等）则并行；否则先在计划里写降级原因，再由本线程按 READY 顺序逐包做完。
3. 共享同一运行目录；写入只经 `crypto_research_ctl.sh`，不手改 `*.tsv`。主张类包（`claim add`）与取数包可并行；同一键的重复写入以后写覆盖为准，包与包之间不抢同一条 ctl 写命令的中间状态。
4. 汇合（各 worker 回报验收）后再 `wave`，直到 `WAVE: done`。

## 锁与 BUSY

同一运行同一时刻只有一条 ctl 命令在执行（运行目录的 `.lock`，一条命令从取锁到结束全程持有）。第二条命令最多等 120 秒；等不到就打印 `BUSY: another crypto_research_ctl.sh holds the lock …` 并退出 1，什么都没读也没写。见到 BUSY 就原样重跑同一条命令，不换命令、不手改账本。`market`、`fundamentals`、`peer add` 这类取数命令持锁期间，其他包的命令会排队等它。

## 命令

```bash
bash scripts/crypto_research_ctl.sh wave <运行编号>
```

只读。输出含 `WAVE:`、`READY:`、`PACKET:`、`HINT:`、`NOTE:`。
