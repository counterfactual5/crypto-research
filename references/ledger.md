# ledger.md — 运行目录、账本表、封条与锁

边界：本文件只讲账本本身（目录布局、表的列、封条、锁、退出码）。数据项与公式在 [market.md](market.md)；完整设计在 `docs/design/pipeline.md`。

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
| `peers.tsv` | 同业集（估值阶段） | 编号（p 加两位）、CoinGecko id、协议标识、依据 |
| `state.tsv` | 阶段状态 | 阶段、状态（todo / done） |
| `raw/` | 原始响应 `<name>.body` 与 HTTP 状态 `<name>.status` | - |
| `seal` | 一行 `v2:<sha256>` | - |

没有表头，制表符分隔。时刻都是 `YYYY-MM-DDTHH:MM:SSZ`。`n.d.` 行的 value 写 `n.d.`，source 与 endpoint 写试过的来源与端点，理由在 note。测算行 source=`测算`、endpoint=`-`、note=`inputs:` 加用到的 key。

## judgments.tsv 的行形

按类型分配号：论点 `t`、路标 `s`、催化 `e`、假设 `a`、情景 `b`、裁定 `r`、评级 `v`，各记各的两位序列。除编号与类型外的十二列：

- 论点（`thesis`）：「论点」列是 `-`，「内容」列是论点原文，「引用」列是它引用的主张编号与事实 key（`c01;fees_30d` 这样按命令行顺序）。
- 路标（`signpost`）：「论点」与「引用」列是所属论点或情景的编号，「观测量」「阈值」「时点」三列齐全。
- 催化（`catalyst`）：「日期」「来源」「影响」三列（high 是 🔴 须行动、medium 是 🟡 跟踪、low 是 ⚪ 知悉）。
- 假设（`assumption`）：「内容」列是 `键=值（依据：…）`，「观测量」列是键、「阈值」列是值，「来源」「引用」列是证据；没有证据时「来源」列 `[待证据]`、「状态」列 `待证据`。
- 情景（`scenario`）：「内容」列是 `名称：经营假设`，「观测量」列 `revenue,multiple`，「阈值」列是两个比例，「时点」列 `12 个月后`。
- 裁定（`ruling`）：「内容」列是 `目标价跟第 N 法；另一法折价的原因：…`，「观测量」列 `tp_method1,tp_method2`，「阈值」列是 N。
- 评级（`rating`）：由估值脚本写、不由人登记，「内容」列是 `档位（目标空间 x%）；评级口径: …`，「观测量」列 `upside_base`，「阈值」列是目标空间，「时点」列 `12 个月后`，「来源」列 `docs/SPEC.md:77`，「引用」列 `tp_base;price`。
- 「状态」列平时是 `-`；撤回写 `已撤回（<原因>）`，被同键、同档情景或重算的评级行取代写 `已被 <新编号> 取代`——行留在账本里，闸门与报告只看没有被取代的行。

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
