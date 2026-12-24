# fundamentals.md — 边界：回答基本面阶段的数据项、协议标识规则、主张命令与完成闸门；不回答：主张怎么核验（thesis.md）与同业怎么取数（valuation.md）

边界：本文件只讲基本面阶段（`scripts/fundamentals/` 与 `scripts/claims/`，含 claims.tsv 的列）。账本、封条与退出码在 [ledger.md](ledger.md)；行情阶段的供应量三行在 [market.md](market.md)；端点可用性实测在 本地数据源笔记 `docs/design/data-sources.md` §2 与 §3；完整口径在 本地设计笔记 `docs/design/pipeline.md` §3 与 §5。

## 脚本入账的行（facts.tsv）

| key | 含义 | 单位 | 取法 |
|---|---|---|---|
| `non_circulating` | 总量 − 流通量 | 枚 | 测算，读行情阶段入账的 `circ_supply`、`total_supply` 两行，不重新取数；note 写两边的值、各自的口径（流通量/总量）与截至时刻；一个输入是 `n.d.` 时整行 `n.d.` 并沿用那个输入的理由。与行情并行时：两行都还不在账本则脚本部分跳过该键（不写「没有行」类 `n.d.`），由 `fundamentals --done` 补算；仍没有供应量行则退出 3 |
| `tvl` | 当前 TVL | USD | DefiLlama `/tvl/{slug}`；响应是裸数字、没有时间戳，`as_of` 取请求时刻 |
| `fees_30d`、`fees_90d`、`fees_1y` | 近 30/90/365 天的费用序列 | USD | `/summary/fees/{slug}?dataType=dailyFees` 的 `totalDataChart`（每点 `[unix 秒, 当日值]`，一日一点）末尾 N 个点之和；口径：提供方 dailyFees 序列（毛/净及扣减项以提供方对该协议的定义为准，不自称为「毛费用」） |
| `revenue_30d`、`revenue_90d`、`revenue_1y` | 近 30/90/365 天的协议收入 | USD | 同上，`dataType=dailyRevenue`；口径：协议收入 |
| `holders_revenue_30d`、`holders_revenue_90d`、`holders_revenue_1y` | 提供方定义的持币人收入 | USD | 同上，`dataType=dailyHoldersRevenue`；口径：提供方 dailyHoldersRevenue 序列（不同协议可指链上回购销毁、分红或合计，如回购类代币即为回购销毁额，不预设「非回购」） |

- 序列不足所选窗口的连续 UTC 日记 `n.d.`，理由 `历史不足（现有 N 天，需要 M 天）`。
- 求和由流水线自己做，不用提供方自带的 `total30d` / `total1y`（口径自主）。
- 没有响应或 5xx/401/403/408/429 记 `n.d.` + `源不可用`；来源有响应但没有这个数据（其余 4xx、2xx 缺字段）记 `n.d.` + `检索范围内未发现`。都不补 0。

## 口径纪律（TVL=0 与购毁口径）

1. **TVL=0 不自编解释**：DefiLlama `/tvl/{slug}` 返回 `0`（部分非 DeFi 或费用型协议在该口径下就是 `0`）时，按 `0` 如实入账并写明「DefiLlama TVL 口径下为 0」。不得编造「锁仓在别处」「口径坏了」「没有真实质押」等未经来源证实的解释，也不把 `TVL=0` 单独当成利好或利空；边界说明写进 `--basis`。
2. **购毁口径 ≠ 全部营业收入**：先核对 DefiLlama 方法学。若该协议的 `fees`/`revenue`/`holders_revenue` 序列实际只统计链上代币回购销毁的美元价值（不含订阅、API 等离链收入），`--basis` 与 `value_capture` 主张里必须写明「该口径为链上购毁金额，非项目全部收入；公司自报 ARR 未经审计且持币人对公司收入/金库无直接权利」，不得把它直接称为总收入去算收入倍数。

## 协议标识（slug）

- DefiLlama 没有按名称查 slug 的可用小接口（2026-12-08 实测 `/search-protocol/{query}` 404；`/protocols` 约 9.8 MB 不取），slug 由人给出并写明依据。
- 第一次用 `fundamentals <运行编号> --llama <slug> --basis "<依据>"` 登记，写进 scope.tsv（键 `llama_slug`，值与依据各一列）。登记时用当前 TVL 请求验证一次：
  - HTTP 404（或其余 4xx）、或 2xx 响应不是数字 → 标识不对：退出 3，不登记、不入账；
  - 没有响应、或 5xx/401/403/408/429 → 记 `源不可用`，标识照常登记。
- 不带 `--llama` 时用 scope.tsv 里已登记的标识；此时 TVL 请求失败按上表记 `n.d.`，不再拒绝。

## 主张（claims.tsv，六列）

`claim <运行编号> add --topic <inflation|unlocks|value_capture|buyback_execution|event_approval|event_execution|event_impact> --text "<主张>" --source "<URL 或文档名>" [--date <YYYY-MM 或 YYYY-MM-DD>] [--note "<备注>"]`

- 列：编号（`c01` 起两位数字）、主题、主张、来源、日期（没有则 `-`）、核验状态（`未核验`；核验在论点阶段做）。`--note` 有值时并进主张一格（`主张（备注：…）`）。
- **写原子短句，别写多事实长段落：** `--text` 一句只写一个能独立判真伪的事实（如「初始供应为 100M」「官方年排放自 2026-10 起从 3M 降至 2M」），不要把供应分配、排放、团队解锁、回购机制塞进一个长段落——核验者只要对长段里一个口径投反驳，整条都无法确认。含 `$` 金额时 `--text` 必须用**单引号**包住（如 `--text '新订阅每月 2 美元触发购毁'`），否则双引号下 shell 会把 `$2` 当位置参数吞成空白。`--note` 会拼进第 3 列原文，核验按整格逐字匹配，不要把临时说明或备选口径塞进 `--note`。
- 基本完成后仍可用 `claim add` 追加新主张（只增不改旧行原文）；但若要让新主张被 `verify` 核验为 `已确认`，必须在论点 `thesis --done` 之前完成追加并重跑 `verify`（详见 `thesis.md`「核验：先让主张立住」）。
- 成功打印编号。主题不在三个之内退出 2；`--date` 形状不对退出 2；缺来源、解锁主张缺月份（正文恰为 `检索范围内未发现` 时可省略月份）、主张或来源或备注带制表符/换行、文本为空都是拒绝（退出 1）——都不写任何内容。
- `claim <运行编号> list` 打印全表（无表头，制表符分隔）。

## 状态与完成闸门

- state.tsv 里 `fundamentals` 行的值：`todo`（脚本部分没做）→ `script`（脚本部分已做，主张与闸门待办）→ `done`。`init` 写入 `todo`；本阶段加入前建的运行没有这一行，按 `todo` 处理。
- `fundamentals <运行编号> --done`：
  1. 脚本部分还没做（状态不是 `script`/`done`）→ 退出 3；
  2. 若 `non_circulating` 行缺失（并行时脚本部分可能跳过），按已入账的供应量测算补写；供应量行仍不在 → 退出 3，提示先完成 `market`；
  3. 第 5 节每一项（流通量、总量、上限、TVL、费用、收入、差额）要么有值、要么有带理由的 `n.d.`，缺了退出 3 并点名，什么都不写；
  4. 三个主题（通胀 `inflation`、解锁 `unlocks`、价值捕获 `value_capture`）**各至少一条主张**；缺的主题退出 3、**不代写** `检索范围内未发现`（避免先 `--done` 再补主张留下假「未发现」行）。确无检索无获时，由驱动者 `claim add --topic … --text 检索范围内未发现 --source …`；
  5. 都齐了把状态置为 `done`，打印 `基本面完成`，并点名 `源不可用` 的项。

- 回购成交、日期及代币处置用 `buyback_execution` 主张，引可复核的执行记录。预算或提议仍用 `value_capture`，不当作实际买入。催化进度核验使用 `event_approval` / `event_execution` / `event_impact`。
- 价值捕获主张回答「谁拿到钱」：销毁 / 回购销毁 / 费用分红进持币人，还是只进金库。全部登记为 `检索范围内未发现` 时，估值第二法记 `源不可用（无持币人路径）`（金库余额不是持币人现金流）。
- 解锁主张回答「供给怎么变」：有实质解锁表时，估值假设 `supply_12m` 不得几乎等于当前流通（偏离 <2% 时闸门拒绝）；口径是流通 + 净增发 − 销毁 + 计划解锁。
