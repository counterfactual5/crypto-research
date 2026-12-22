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

- 没有响应，或 HTTP 5xx、401、403、408、429 → `源不可用`；2xx 缺字段、400、404 及其余 4xx → `检索范围内未发现`。都不补 0。
- `closes` 只试 Binance klines 与 CoinGecko `market_chart`：无 Binance 交易对（HTTP 400）时全靠 CoinGecko；再遇 429 则 closes 与派生项成片 `n.d.`，行情完成时打印 NOTE，稍后重跑 `market`。现价若只剩单源（如仅 DefiLlama）也会 NOTE。
- `price_*` 这类各带一行的同数据项做双源校验：与中位数相差超过 5% 的行在 note 标 `DISAGREE` 与幅度（如 `DISAGREE 7.0%`）；排后面的备选来源不参与分歧标注。
- 现价（`price`）没有记录就不放行：market 退出 3 并指出缺现价，其余数据项不入账。
- 恐惧与贪婪指数是全市场的情绪读数（一天一个，UTC），不是本资产的情绪；它的输入含价格与成交，只供短期观察，估值与评级不读它。读数按日历日取：要的那天不在响应里记 `历史不足（现有 N 个读数，最近 8 天缺 M 天）`，不用相邻一天的读数顶替；读数不是 0 到 100 的数记 `检索范围内未发现`，不截到 0 或 100；档位照提供方原文入账。这个源取不到时五个数据项各记一笔理由，行情阶段照常完成。
