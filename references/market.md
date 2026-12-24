# market.md — 边界：回答行情阶段取哪些数据项、怎么算、来源优先级与 `n.d.` 的规则；不回答：估值怎么用这些数（valuation.md）与表的列（ledger.md）

边界：本文件只讲行情阶段（`scripts/market/`）。账本与退出码在 [ledger.md](ledger.md)；端点可用性实测在 本地数据源笔记 `docs/design/data-sources.md` §1（要看某个端点长什么样先读那里）；完整口径在 本地设计笔记 `docs/design/pipeline.md` §2 与 §4。

## 原始项与来源优先级

按顺序试到第一个成功为止，`source` 写数据提供方（CoinGecko / Binance / DefiLlama），endpoint 写接口路径；排后面的来源只在前面失败后才试。

| key | 单位 | 来源优先级 |
|---|---|---|
| `price_binance` / `btc_price_binance` | USD | Binance 24hr ticker（`<TICKER>USDT` / `BTCUSDT`） |
| `price_coingecko` / `btc_price_coingecko` | USD | CoinGecko simple/price |
| `price_llama` / `btc_price_llama` | USD | coins.llama.fi prices/current（一次请求带两个 id） |
| `market_cap` | USD | CoinGecko coins/{id} → simple/price |
| `fdv`、`circ_supply`、`total_supply`、`max_supply`、`ath`、`ath_date`、`volume_24h` | USD / 枚 / 日期 | CoinGecko coins/{id}（max_supply 未设上限 = `检索范围内未发现`） |
| `change_24h` | % | Binance 24hr ticker → CoinGecko coins/{id} |
| `fear_greed`、`fear_greed_class`、`fear_greed_7d_ago` | 点 / 档 / 点 | Alternative.me fng/（只有一个来源；单源、没有备选） |
| `closes` / `btc_closes` | 点 | Binance klines 与 CoinGecko market_chart（200 天）都取，根数多的那个，一样多取在前的 |

`closes` 的最后一根是进行中的一天：Binance 是还没收盘的那根，CoinGecko 是请求时刻那个点（其余只取 00:00 UTC 的点）。

## 测算项

全部在同一根 `closes` 上算；窗口不够记 `n.d.`，理由 `历史不足（现有 N 根，需要 M 根）`（按收盘根数计）。

| key | 公式 | 单位 |
|---|---|---|
| `price` / `btc_price` | 可得 `price_*` 的中位数，note 列 `inputs:`；只有一个来源加 `单源` | USD |
| `ret_1d/7d/30d/90d`、`btc_ret_*` | `close[t]/close[t−k]−1`（价格比，×100 记 %） | % |
| `excess_30d/90d` | 本资产区间收益减 BTC 同期收益 | % |
| `dd_from_ath` | `close[t]/ath−1` | % |
| `pos_90d` | 近 90 根里 `(last−min)/(max−min)` | - |
| `high_20d/55d/200d`、`low_*` | 近 N 根收盘的最高、最低 | USD |
| `vol_30d` | 近 30 个对数收益的总体标准差 × √365（×100 记 %） | % |
| `beta_90d`、`corr_90d` | 近 90 个（至少 60 对，两序列按日期对齐）对数收益上对 BTC 的 beta 与相关 | - |
| `z_1d` | 最新对数收益在近 90 个（含自己）里的标准分（总体标准差） | - |
| `fear_greed_chg_7d` | 最新读数减 7 天前那一天的读数 | 点 |
| `fear_greed_avg_30d` | 最新一天与它之前 29 天的读数平均 | 点 |

## 失败分类与分歧

- 没有响应，或 HTTP 5xx、401、403、408、429 → `源不可用`；2xx 缺字段、400、404 及其余 4xx → `检索范围内未发现`。都不补 0。CoinGecko `coins/{id}`、`simple/price`、`market_chart`（本币与 BTC 日线）、scope 阶段的 `/search`，以及估值 `--paprika` 备用源的 CoinPaprika `/v1/tickers` 请求都对 `源不可用`（`down` 类）自动重试（最多共 3 次尝试）。HTTP 429 按响应的 `Retry-After` 等待（取数命令在第二行输出秒数，最多等 30 秒），没给就等 3 秒再 10 秒，因为限流按分钟计，0.2 秒清不掉；其余 `down` 间隔 0.2 秒。400/404 等 `not_found` 类不重试、立即返回。**改规则理由**：`market_chart`（本币与 BTC 日线）、scope `/search` 与同业 CoinPaprika `/v1/tickers` 原先漏包 `retry_down`，联网实测中一次瞬时 429/断连就把日线、资产身份或备用源市值打挂；现补齐到同一 `retry_down` 口径。
- **`coins/{id}` 源不可用时的 CoinPaprika 惰性兜底（规则变更说明）**：仅当 `coins/{id}` 响应被分类为 `down`（`源不可用`，不含 2xx 正常响应只是缺 `max_supply` 字段，也不含 400/404）且 `market_cap`/`circ_supply`/`total_supply` 中仍有 `n.d.` 时，请求 `https://api.coinpaprika.com/v1/tickers`（同样走 3 次重试）。候选币须满足符号 `symbol` 与本资产 `ticker` 相同（不分大小写）、名称或 id（去掉符号前缀）与本资产的 `coingecko_id` 或 `llama_slug` 一致（只比字母数字；只按符号猜会认到同名包装币）、且其价格 `price` 与账本现价 `price`（中位数行）偏离不超过 15%（账本无数值 `price` 时不接受任何候选——没有价格锚宁可不填），按 `quotes.USD.market_cap` 降序取市值最大者，只填仍为 `n.d.` 的 `market_cap`（USD）、`circ_supply`（枚）、`total_supply`（枚），`source` 记 `CoinPaprika`、endpoint `/v1/tickers`。
  - **不填 `max_supply`**（避免把 uncapped 或未知上限误填成固定上限）；不覆盖已有数值的行（如已从 `simple/price` 取得的 `market_cap`）；兜底请求失败或无合格候选时，原 `n.d.` 行的 `value`/`source`/`endpoint`/`note` 逐字节保持原样。
  - **改规则理由**：实测 r035 在 CoinGecko 429 限流时整片 `circ_supply`/`market_cap` 记 `n.d.`，随后驱动者据此跳过补数、拿占位分母算目标价。瞬时 429 先自动重试；仍限流时用价格锚交叉校验过身份的第二源补市值与供应量；但不拿 2xx 缺字段（如无固定上限）去第二源硬找上限，也不在兜底失败时改写原始缺数痕迹。
- `closes` 只试 Binance klines 与 CoinGecko `market_chart`：无 Binance 交易对（HTTP 400）时全靠 CoinGecko；再遇 429 则 closes 与派生项成片 `n.d.`，行情完成时打印 NOTE，稍后重跑 `market`。现价若只剩单源（如仅 DefiLlama）也会 NOTE。
- `price_*` 这类各带一行的同数据项做双源校验：与中位数相差超过 5% 的行在 note 标 `DISAGREE` 与幅度（如 `DISAGREE 7.0%`）；排后面的备选来源不参与分歧标注。
- 现价（`price`）没有记录就不放行：market 退出 3 并指出缺现价，其余数据项不入账。
- **流通量缺失的补数窗口（`next` 提示）**：`market` 完成后若 `circ_supply` 仍为 `n.d.`，`next` 在论点阶段提示先重跑 `market <运行编号>` 补数（`circ_supply` 是估值 `supply_12m` 比值闸与第二法分母的关键锚）；提示行放在最后一行 `NEXT:` 命令之前（保持 `tail -n 1` 读 `NEXT:` 的约定）。`thesis --done` 之后行情与基本面入账锁定，不可再重跑 `market` 改数——所以补流通量必须在论点完成之前做。
- 恐惧与贪婪指数是全市场的情绪读数（一天一个，UTC），不是本资产的情绪；它的输入含价格与成交，只供短期观察，估值与评级不读它。读数按日历日取：要的那天不在响应里记 `历史不足（现有 N 个读数，最近 8 天缺 M 天）`，不用相邻一天的读数顶替；读数不是 0 到 100 的数记 `检索范围内未发现`，不截到 0 或 100；档位照提供方原文入账。这个源取不到时五个数据项各记一笔理由，行情阶段照常完成。
