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
| `state.tsv` | 阶段状态 | 阶段、状态（todo / done） |
| `raw/` | 原始响应 `<name>.body` 与 HTTP 状态 `<name>.status` | - |
| `seal` | 一行 `v2:<sha256>` | - |

没有表头，制表符分隔。时刻都是 `YYYY-MM-DDTHH:MM:SSZ`。`n.d.` 行的 value 写 `n.d.`，source 与 endpoint 写试过的来源与端点，理由在 note。测算行 source=`测算`、endpoint=`-`、note=`inputs:` 加用到的 key。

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
