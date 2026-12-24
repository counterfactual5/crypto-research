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
| 3 | `W3_risk`（单包，串行） | 估值 done |
| 4（起草） | `W3_report_draft`（单包，串行；第 1–7 章未写齐时） | 风险 done |
| 4（执行与渲染） | `W4_report` | 风险 done 且第 1–7 章草稿已写入 |
| done | — | 报告 done |

同业短名单只选题；`peer add` 才薄取数。不对竞品跑完整投研。

**改规则理由（W3 不再与报告起草假并行）**：`narrative set` 与 `narrative list` 在代码里都要求 `risk done`（`stage_gates_write` / `stage_gates_read`），原先把 `W3_risk` 与 `W3_report_draft` 放在同一波同轮派工是假并行——实测并行投研中起草 worker 在风险 done 前连撞 7 次 `GATE: 风险阶段还没完成：报告接在风险之后`，且禁读 `narr list` 导致盲写出无标签裸占位坏句。现保持风险前置闸不动（不放宽 `risk done` 写闸/读闸），改为：W3 只派 `W3_risk`；风险 done 后若第 1–7 章草稿未写齐，`wave` 在 W4 先单包派 `W3_report_draft`；账本 1–7 章全部有非空草稿后再单包派 `W4_report` 做执行卡与 `report --done`。单包串行三步（风险 → 起草 → 执行与渲染）消除了抢闸与盲写，代价只是起草排在风险之后。

## 派工

1. 用户激活本 skill 后，由驱动者执行 ctl；`init` 后主循环为 `wave`。
2. 每个 `PACKET:` 对应 `references/waves/<id>.md`，一包一个 worker。同一轮把本波 READY 全部派出：宿主能发起并行 worker（Task / Agent 等）则并行；否则先在计划里写降级原因，再由本线程按 READY 顺序逐包做完。`READY:` 只有 1 个包时开一个 worker 或本线程直接做即可，不要拆派额外子任务，也不要把后续波的包提前并入并行。
3. 共享同一运行目录；写入只经 `crypto_research_ctl.sh`，不手改 `*.tsv`。主张类包（`claim add`）与取数包可并行；同一键的重复写入以后写覆盖为准，包与包之间不抢同一条 ctl 写命令的中间状态。
4. 汇合（各 worker 回报验收）后再 `wave`，直到 `WAVE: done`。

## 锁与 BUSY

同一运行同一时刻只有一条 ctl 命令在执行（运行目录的 `.lock`，一条命令从取锁到结束全程持有）。第二条命令最多等 120 秒；等不到就打印 `BUSY: another crypto_research_ctl.sh holds the lock …` 并退出 1，什么都没读也没写。见到 BUSY 就原样重跑同一条命令，不换命令、不手改账本。`market`、`fundamentals`、`peer add` 这类取数命令持锁期间，其他包的命令会排队等它。

## 命令

```bash
bash scripts/crypto_research_ctl.sh wave <运行编号>
```

只读。输出含 `WAVE:`、`READY:`、`PACKET:`、`HINT:`、`NOTE:`。
