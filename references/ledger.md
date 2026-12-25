# ledger.md — 边界：回答运行目录有哪些表、每张表的列、封条与锁怎么工作、退出码各是什么；不回答：各阶段怎么算、命令怎么敲（在各阶段的参考文件与 SKILL.md）

边界：本文件只讲账本本身（目录布局、表的列、封条、锁、退出码）。数据项与公式在 [market.md](market.md)；完整设计在 本地设计笔记 `docs/design/pipeline.md`。

## 运行目录

`$CRYPTO_RESEARCH_HOME/r<NNN>-<yyyymmdd>/`（默认家目录 `<skill目录>/workspace/`）。编号 = 现有最大编号 + 1，只增不复用（高水位记在家目录 `.seq`）。编号是三位：同一个家目录建满 999 个运行后，编号进位成四位（`r1000-…`），入口不再接受四位的运行编号——换一个家目录或清掉 `.seq` 重来。`init` 另外锁家目录分配编号；每个运行目录一把锁（`<run>/.lock`，perl flock 经 fd 9，等待上限 120 秒）。

## 文件与列

| 文件 | 内容 | 列 |
|---|---|---|
| `run.id`、`question.txt` | 编号与用户原话（原样） | - |
| `scope.tsv` | 资产身份 | 键、值、依据 |
| `facts.tsv` | 数字（原始与测算） | key、value、unit、source、endpoint、as_of、fetched_at、note |
| `series/*.tsv` | 日线收盘序列 | date、close |
| `claims.tsv` | 主张与核验结果 | 编号（c 加两位）、主题、主张、来源、日期、核验状态、核验引用、引句核对、独立性、标注（后四列由论点阶段的 verify 首次写下时补齐） |
| `judgments.tsv` | 模型的判断 | 编号、类型、论点、内容、观测量、阈值、时点、日期、来源、影响、引用、状态、登记时间 |
| `narrative.tsv` | 各章文字（报告阶段，一章一行） | 章（1-7）、文字（数字与引用写成占位引用）、登记时间 |
| `peers.tsv` | 同业集（估值阶段） | 编号（p 加两位）、CoinGecko id、协议标识、依据 |
| `risks.tsv` | 风险发现与三态覆盖（风险阶段） | 类别、状态（有记录 / 检索范围内未发现 / 源不可用）、说明、来源、严重度、所影响的论点、登记时间 |
| `sources.tsv` | 来源表，编号就是报告里的 `[n]`；登记事实或主张时由账本按（层级、发布主体、文档或系统名、URL）去重登记，测算行、`n.d.` 行与无法去重的主张来源不入，编号 `n01` 起连续 | 编号（n 加两位）、层级（一手 / 二手）、发布主体、文档或系统名、发布日、检索于、URL |
| `state.tsv` | 阶段状态 | 阶段、状态（todo / done） |
| `raw/` | 原始响应 `<name>.body` 与 HTTP 状态 `<name>.status` | - |
| `seal` | 一行 `v2:<sha256>` | - |

没有表头，制表符分隔。时刻都是 `YYYY-MM-DDTHH:MM:SSZ`。`n.d.` 行的 value 写 `n.d.`，source 与 endpoint 写试过的来源与端点，理由在 note。测算行 source=`测算`、endpoint=`-`、note=`inputs:` 加用到的 key。

`facts.tsv` 中由估值脚本维护、供报告核对的专用 key（不手改）：`peer_excluded_<pid>`（`peer exclude` 写 `1`，note 记 `reason_code=<code>; refs=<编号列表>; exclude_reason=<原因>`（旧账本无前缀 note 兼容）；`peer include` 写 `0`、note `include_reason=<原因>`；被排除同业不进中位/市值加权/`peer_flow_n`/`--done` 极端检查，报告标「未入样」并列理由码）、`holder_share_tier`（`assumption add --key holder_share --tier <A|B|C|D>` 同步 upsert，值 `A`–`D`，note `tier=…; band=<lo>-<hi>; value=…; hs_id=…`；不落 `judgments.tsv` 的 13 列形状）、`valuation_holder_share_tier`（每次主窗 `compute` 写：区间内 `ok`、区间外 `warn`（note 以 `holder_share 档位区间偏离提示：` 开头）、未登记 `holder_share` 或无 `holder_share_tier` 旧账本记 `-`；纳入 `valuation --done` 重算对账，偏离时 BRIEF 结论/必须知道与第 5 章强制披露，`warn` 本身不阻断）、`valuation_primary_deviation`（短窗主窗相对 365d 中位偏离 >5× 时：365d 有效同业 `n365>=2` 记 `n.d.` 并把目标价与评级改为 `n.d.`/无法评级；`n365<2` 记 `warn` 保留目标价但 BRIEF 强制披露「不宜作强结论」；无偏离记 `-`）、`valuation_peer_spread`（主窗实际入样费用或收入倍数 `max/min > 10×` 记 `warn` 并在 note 写明跨度与样本数，未触发或不足 2 家记 `-`；单位 `-`，纯展示提示不改样本与目标价）与 5 个排除前后对照键（`no_exclude_peer_median_mult_fees`、`no_exclude_peer_median_mult_revenue`、`no_exclude_peer_median_mult_holders_revenue`、`no_exclude_tp_method1`、`no_exclude_tp_method2`：存在被 `peer exclude` 排除同业时写「假设未排除」口径的同业中位与第 1/2 法目标价供对照展示；无被排除同业时统一写 `-` 表示不适用，不计缺数统计）。

## judgments.tsv 的行形

按类型分配号：论点 `t`、路标 `s`、催化 `e`、假设 `a`、情景 `b`、裁定 `r`、评级 `v`、执行卡 `x`，各记各的两位序列。除编号与类型外的十二列：

- 论点（`thesis`）：「论点」列是 `-`，「内容」列是论点原文，「引用」列是它引用的主张编号与事实 key（`c01;fees_30d` 这样按命令行顺序）。
- 路标（`signpost`）：「论点」与「引用」列是所属论点或情景的编号，「观测量」「阈值」「时点」三列齐全。
- 催化（`catalyst`）：「日期」「来源」「影响」三列（high 是 🔴 须行动、medium 是 🟡 跟踪、low 是 ⚪ 知悉）。
- 假设（`assumption`）：「内容」列是 `键=值（依据：…）`，「观测量」列是键、「阈值」列是值，「来源」「引用」列是证据；没有证据时「来源」列 `[待证据]`、「状态」列 `待证据`。
- 情景（`scenario`）：「内容」列是 `名称：经营假设`，「观测量」列 `revenue,multiple`，「阈值」列是两个比例，「时点」列 `12 个月后`。
- 裁定（`ruling`）：「内容」列是 `目标价跟第 N 法；另一法折价的原因：…`，「观测量」列 `tp_method1,tp_method2`，「阈值」列是 N。
- 评级（`rating`）：由估值脚本写、不由人登记，「内容」列是 `档位（目标空间 x%）；评级口径: …`，「观测量」列 `upside_base`，「阈值」列是目标空间，「时点」列 `12 个月后`，「来源」列 `references/valuation.md`，「引用」列 `tp_base;price`。
- 执行卡（`execution`，报告阶段经命令登记）：「论点」列是论点的编号；「内容」列是 `入场 <区间>；证伪位 <止损价>；再评估 <编号>`；「观测量」列是入场区，「阈值」列是止损价，「时点」「日期」「来源」「影响」列是 `-`；「引用」列是 `入场依据的事实 key;止损依据的事实 key 或 s 编号;再评估用的 e 或 s 编号`（三段按序，段内逗号隔开）。执行卡不给仓位比例，仓位由用户定。
- 「状态」列平时是 `-`；撤回写 `已撤回（<原因>）`，被同键、同档情景、重算的评级或再登记的执行卡取代写 `已被 <新编号> 取代`——行留在账本里，闸门与报告只看没有被取代的行。

## 封条

`seal` = `v2:<sha256>`，盖在 `run.id`、`question.txt` 和运行目录下全部 `*.tsv`（含 `series/`）上，顺序固定：run.id、question.txt、根表按名排序、序列表按名排序；每个文件按 `[文件名]` + 字节数 + `:` + 内容进哈希。每次写入后经临时文件加改名重算一次。任何读写命令先验封条：对不上 → stderr 打印 `LEDGER TAMPER`，退出 12。唯一写入者是 `scripts/ledger/Ledger.pm`。

## 退出码

| 码 | 含义 |
|---|---|
| 0 | ok |
| 1 | refused（运行不存在、锁超时 BUSY、账本没有封条） |
| 2 | usage（参数缺失或形状不对） |
| 3 | gate not met（阶段闸门没过） |
| 12 | LEDGER TAMPER（账本被手改或读不出来；不要修复，另起新运行） |
