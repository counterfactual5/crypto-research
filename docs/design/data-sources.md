# 数据源与可用性记录

本文件只讲数据源：每个端点取什么、响应多大、哪天实测可用。怎么换源、什么时候记 `n.d.` 在 `docs/design/pipeline.md` 第 2 节。一次实测只证明「那天这个端点对免密钥请求有响应」，不证明字段齐全或数值正确；字段靠各阶段的夹具，数值靠联网冒烟（第 4 节）。

最后一次全量实测：2026-12-08，macOS，curl 8.7.1，不带任何密钥。

## 1. 行情（第一个功能用）

| 提供方 | 端点 | 取什么 | 状态 | 响应大小 | 备注 |
|---|---|---|---|---|---|
| CoinGecko | `/api/v3/coins/{id}?localization=false&tickers=false&market_data=true&community_data=false&developer_data=false&sparkline=false` | 市值、完全稀释估值、三种供应量、历史最高、24 小时成交额与涨跌 | 200 | 约 30 KB | 字段最全的单次请求 |
| CoinGecko | `/api/v3/simple/price?ids=…&vs_currencies=usd&include_market_cap=true` | 最新价与市值 | 200 | 约 120 B | 没有时间戳，`as_of` 只能取请求时刻 |
| CoinGecko | `/api/v3/coins/{id}/market_chart?vs_currency=usd&days=200&interval=daily` | 日线价格序列 | 200 | 约 20 KB | 200 天给 201 个点；最后一点的时间戳是请求时刻，不是 00:00 UTC |
| CoinGecko | `/api/v3/search?query=…` | ticker 到 CoinGecko id | 200 | 约 12 KB | 一个 ticker 多个候选，见第 3 节 |
| CoinGecko | `/api/v3/coins/markets?vs_currency=usd&ids=…` | 候选的市值排名 | 200 | 约 0.8 KB | 给代币解析做市值比较 |
| Binance | `/api/v3/ticker/24hr?symbol=…USDT` | 最新价与 24 小时涨跌 | 200 | 约 0.5 KB | 以 USDT 计价 |
| Binance | `/api/v3/klines?symbol=…USDT&interval=1d&limit=1000` | 日线 OHLCV | 200 | 约 37 KB（200 根） | 根数受上线时间限制，见第 3 节 |
| DefiLlama | `coins.llama.fi/prices/current/coingecko:{id}` | 最新价 | 200 | 约 120 B | 第三价源，带时间戳与置信度 |
| DefiLlama | `coins.llama.fi/prices/current/{chain}:{address}` | 合约地址的最新价 | 未测 | — | 基本面阶段需要时再测 |
| Alternative.me | `/fng/?limit=30` | 恐惧与贪婪指数（最新 30 天） | 200 | 约 3 KB | 2026-12-10 实测；路径是 `/fng/`，`/api/v3/fng/` 是 404。单源，没有备选；见第 3 节 |
| Hyperliquid | `POST api.hyperliquid.xyz/info`，`{"type":"metaAndAssetCtxs"}` | 各资产的资金费、未平仓合约、标记价 | 200 | 约 73 KB | 后续阶段用 |

## 2. 基本面与估值（后续阶段用）

| 提供方 | 端点 | 取什么 | 状态 | 响应大小 | 备注 |
|---|---|---|---|---|---|
| DefiLlama | `/tvl/{slug}` | 当前 TVL | 200 | 约 20 B | 最轻的一个 |
| DefiLlama | `/protocol/{slug}` | 协议全貌（描述、链、TVL 序列） | 200 | 约 11 MB | 太重，能避则避 |
| DefiLlama | `/protocols` | 全部协议 | 200 | 约 9.8 MB | 太重，能避则避 |
| DefiLlama | `/summary/fees/{slug}?dataType=dailyFees` | 日费用序列 | 200 | 约 72 万 B | 加 `excludeTotalDataChart=true` 也没变小 |
| DefiLlama | `/summary/fees/{slug}?dataType=dailyRevenue` | 日收入序列 | 200 | 约 72 万 B | 口径（费用、收入、协议收入）逐项标明 |
| DefiLlama | `/summary/fees/{slug}?dataType=dailyHoldersRevenue` | 持币人收入提供方日序列 | 2026-12-10 Aave 实测返回 `totalDataChart` | — | 数值口径不是实际回购成交；无序列、缺日或限流均不补零 |
| DefiLlama | `/emission/{slug}` | 排放与解锁 | 402 | 66 B | 要付费计划，不做；解锁走主张 |
| DefiLlama | `/search-protocol/{query}` | 按名称查协议标识 | 404 | 15 B | Route not found：没有查 slug 的小接口，slug 由范围阶段登记 |
| CoinGecko | `/api/v3/coins/markets?vs_currency=usd&ids=…` | 同业的市值与完全稀释估值 | 200 | 约 0.8 KB 一个 | 2026-12-09 实测 5 个资产约 3.8 KB，字段 `market_cap`、`fully_diluted_valuation`、`circulating_supply`、`total_volume`；估值阶段登记同业时用，id 不在响应里就是没有这个 id |
| CoinPaprika | `/v1/tickers/{id}` | 备用源：同业的市值（免密钥档没有完全稀释估值字段） | 200 | 约 0.6 KB 一个 | 2026-12-10 实测 `uni-uniswap`：字段 `quotes.USD.market_cap`、`price`、`total_supply`、`max_supply`，没有 `fully_diluted_valuation` 与 `circulating_supply`；只在 CoinGecko 的 `/coins/markets` 没有响应时用（`peer add --paprika <id>`），id 空间与 CoinGecko 不同 |

## 3. 实测中看到的事实

- DefiLlama 的排放接口对免密钥请求返回 402「Upgrade to the paid API plan」，属于付费源。解锁数据没有免费的接口可取，按主张处理（代币经济学文档、官方公告，带来源）。
- DefiLlama 没有按名称查协议标识的可用小接口（`/search-protocol/{query}` 返回 404，`/protocols` 有 9.8 MB）。slug 由范围阶段登记并写明依据，登记后用 `/tvl/{slug}` 验一次。
- DefiLlama 的 `/tvl/{slug}` 回一个裸数字（2026-12-08 实测 hyperliquid 是 `7082796961.84275`；2026-12-09 冒烟是 `7076074938.39939`），没有时间戳，`as_of` 只能取请求时刻。
- DefiLlama 的 `/summary/fees/{slug}?dataType=dailyFees|dailyRevenue` 约 120 KB 的对象里，`totalDataChart` 是 `[unix 秒, 当日值]` 点的列表、一日一点（hyperliquid 2026-12-08 实测 715 点，最后一点是最近一个完整 UTC 日），对象里另有提供方自己的聚合 `total30d`、`total1y`，实测（2026-12-08）与逐日序列对应窗口之和一致；流水线仍自己求和，不采用聚合数。
- Binance 的日线受上线时间限制：HYPEUSDT 实测只有 76 根，不够算 90 天的 beta；CoinGecko 同一资产有 201 个点。日线序列谁够长用谁。
- CoinGecko 的日线（`days=200&interval=daily`）除历史各日的 00:00 UTC 点外，还带进行中那一天的 00:00 点和请求时刻点（2026-12-09 冒烟实测，末两点同日）；序列一天一行，请求时刻点取代进行中那天的 00:00 点。
- CoinGecko `/search` 对「hype」返回 25 个候选，符号恰为 HYPE 的只有 hyperliquid 一个。身份只在符号完全一致的候选唯一时自动选定，否则列出候选、不猜（规则见 `docs/design/pipeline.md` 第 3 节）。
- 同一时刻不同提供方的价与市值口径不同。进估值的数做双源校验，相差超过 5% 两个都记。
- 大响应：`/protocol/{slug}` 11 MB、`/protocols` 9.8 MB、`/summary/fees/{slug}` 约 72 万字节。取数脚本要先把 JSON 解析成需要的那几列再落盘，原始响应留在 `raw/`。
- CoinGecko 的免密钥请求会限流：2026-12-08T19:56Z 一次冒烟（同一天内已连续跑过几次）里 `/api/v3/simple/price` 与日线接口回 HTTP 429。流水线按设计处理——两个现价行记 `n.d.` 加 `源不可用（HTTP 429）`，日线改用 Binance klines（76 根），窗口不够的项记 `n.d.` 加 `历史不足`，现价由剩下两个源得出；同一时刻 `/api/v3/coins/{id}` 仍有响应。免密钥连跑不是一个可靠的取样方式，隔开再跑。
- CoinPaprika 免密钥档：每月 2 万次按 IP 计、每秒 10 次、覆盖 2000 个资产、只限个人用途（商用从 $99/月起），每个响应带 `ratelimit-limit` 与 `ratelimit-remaining`（2026-12-10 实测 `uni-uniswap` 时 remaining 17943）。同一时刻它给 UNI 的市值是 2 390 286 974，CoinGecko 给 2 384 759 063，相差 0.23%，在 5% 的双源阈值内；它的完全稀释估值要自己算（价格 × 总量），按测算行入账。`/v1/search?q=` 会 301 到 `/v1/search/?q=`，取数命令带 `-L` 所以无感，但直接 curl 要跟跳转。按名称搜出来的 id 有歧义（搜 `aave` 给的是 `aave-new`），所以备用源的 id 由登记同业的人显式给出，不按符号猜。
- Alternative.me 的恐惧与贪婪指数：路径是 `https://api.alternative.me/fng/?limit=N`，`/api/v3/fng/` 是 404（2026-12-10 实测，本文件此前记的那个路径是错的）。`limit=40` 与 `limit=31` 都返回所要的个数，一日一个读数（`data[].value` 是字符串，`timestamp` 是当天 00:00 UTC 的 unix 秒，`value_classification` 是提供方的档位原文）；那天最新读数是 5、Extreme Fear。

## 4. 联网冒烟记录

每次联网冒烟追加一行：日期、资产、命令、每项数据的实际来源、没取到的项。第一个功能交付后开始记。

- 2026-12-08 · HYPE · `bash scripts/smoke.sh HYPE`（macOS，curl 8.7.1，免密钥） · 走通：init → scope（CoinGecko /search 唯一符号匹配自动选定 hyperliquid）→ market → `DONE: 行情完成`，facts 打印 41 行。当时冒烟脚本还没有导出 `CRYPTO_RESEARCH_HOME`，这两次运行（含下一条）实际写进了默认家目录 `workspace/` 而不是临时目录；脚本已修，这些运行目录已清理。
- 实际来源（2026-12-08T15:16:51Z 那次运行）：`price_binance`、`btc_price_binance`、`change_24h` = Binance `/api/v3/ticker/24hr`；`price_coingecko`、`btc_price_coingecko` = CoinGecko `/api/v3/simple/price`；`market_cap`、`fdv`、`circ_supply`、`total_supply`、`max_supply`、`ath`、`ath_date`、`volume_24h` = CoinGecko `/api/v3/coins/{id}`；`price_llama`、`btc_price_llama` = DefiLlama `coins.llama.fi/prices/current`（一次请求带 coingecko:hyperliquid 与 coingecko:bitcoin）；`closes` = CoinGecko market_chart（201 点，多于 Binance klines 的 76 根）；`btc_closes` = Binance klines（1000 根，多于 market_chart 的 201 点）；`price` 与 `btc_price` 及全部收益、回撤、分位、波动率、beta、相关系数、标准分为测算行，note 带 `inputs:`。
- 没取到的项：无。三个现价源相差小于 0.3%，没有 `DISAGREE`；max_supply 有值（1 000 000 000），不是 `检索范围内未发现`。
- 2026-12-08T16:22Z · HYPE · `bash scripts/smoke.sh HYPE`（同一环境，家目录情况同上一条；范围阶段修掉 `scope.tsv` 垃圾行之后由维护者复跑，上一条是实现侧的记录） · 走通：init → scope → market → `DONE: 行情完成`，facts 打印 41 行，来源同上一条。那次的值：`price` 58.03（Binance 58.1、CoinGecko 58、DefiLlama 58.03，相差不到 0.2%，没有 `DISAGREE`）、`btc_price` 46373.17、`change_24h` −1.792%、`max_supply` 1 000 000 000、`closes` 201 点（CoinGecko market_chart，多于 Binance klines）、`btc_closes` 1000 根（Binance klines，多于 market_chart 的 201 点）。没取到的项：无。
- 2026-12-08T16:45:04Z · HYPE · `bash scripts/smoke.sh HYPE`（同一环境；smoke.sh 导出 `CRYPTO_RESEARCH_HOME` 修复后的复跑，家目录这次是临时目录，`workspace/` 下没有新增运行） · 走通：init → scope → market → `DONE: 行情完成`，facts 打印 41 行。来源：`price_binance`、`btc_price_binance`、`change_24h` = Binance `/api/v3/ticker/24hr`；`price_coingecko`、`btc_price_coingecko` = CoinGecko `/api/v3/simple/price`；`market_cap`、`fdv`、`circ_supply`、`total_supply`、`max_supply`、`ath`、`ath_date`、`volume_24h` = CoinGecko `/api/v3/coins/{id}`；`price_llama`、`btc_price_llama` = DefiLlama `coins.llama.fi/prices/current`（一次请求带两个 id）；`closes` = CoinGecko market_chart（201 点，多于 Binance klines）；`btc_closes` = Binance klines（1000 根）；`price`、`btc_price` 与全部收益、回撤、分位、波动率、beta、相关系数、标准分为测算行，note 带 `inputs:`。那次的值：`price` 58.29（Binance 58.34、CoinGecko 58.26、DefiLlama 58.29，相差不到 0.1%，没有 `DISAGREE`）、`btc_price` 46446.81、`change_24h` −0.816%、`max_supply` 1 000 000 000、`closes` 201 点、`btc_closes` 1000 根。没取到的项：无。
- 2026-12-09 · HYPE · `bash scripts/smoke.sh HYPE`（macOS，curl 8.7.1，免密钥，家目录为临时目录） · 基本面阶段联网冒烟走通：init → scope → market → fundamentals（默认协议标识 hyperliquid）→ fundamentals --done → `DONE: 基本面完成`，facts 打印 47 行（原记 46 行，是实现侧数错了；2026-12-09 用探针夹具离线复现与联网复跑都数出 41 + 6 = 47 行，更正）。基本面各项的实际来源（2026-12-08T17:56:28Z 那次运行）：`tvl` = DefiLlama `/tvl/hyperliquid`（裸数字 7076074938.39939，as_of 取请求时刻）；费用 `fees_30d` 125756177、`fees_1y` 926539150.69 = DefiLlama `/summary/fees/hyperliquid?dataType=dailyFees` 的 `totalDataChart` 末尾 30/365 个点之和（逐日序列 715 点，最后一点 2026-12-07T00:00:00Z）；收入 `revenue_30d` 95727289、`revenue_1y` 704996551 = 同端点 `dataType=dailyRevenue`；`non_circulating` 712131458.54 = 测算（total_supply 949702250.687251 − circ_supply 237570792.147251，两行沿用行情阶段 CoinGecko `/api/v3/coins/{id}` 的行，note 带两边口径与截至时刻）。通胀、解锁、价值捕获未登记主张，完成闸门代写三行 `检索范围内未发现`。行情阶段：`closes` = CoinGecko market_chart 200 点（本次起实现把进行中那天的 00:00 点让位给请求时刻点，一天一行；同日更早的一次冒烟被「日线序列出现重复日期 2026-12-08」的闸门拦下，正是这个问题，修后复跑走通）；`btc_closes` = Binance klines 1000 根；`price` 58.56（Binance 58.6、CoinGecko 58.56、DefiLlama 58.52，相差不到 0.2%，没有 `DISAGREE`）。没取到的项：无（基本面六个脚本入账项全部有值）。
- 2026-12-08T18:31:41Z · HYPE · `bash scripts/smoke.sh HYPE`（同一环境，家目录为临时目录；修复「已登记协议标识后复跑、TVL 响应不是数字时理由一栏为空」之后的复跑，由维护者执行；行数按输出里八列的行实数） · 走通：init → scope → market → fundamentals → fundamentals --done → `DONE: 基本面完成`，facts 打印 47 行（行情 41 行加基本面 6 行）。那次的值：`price` 59.29（Binance 59.38、CoinGecko 59.29、DefiLlama 59.22169495，相差不到 0.3%，没有 `DISAGREE`）、`btc_price` 47403、`change_24h` 0.27%、`tvl` 7089457815.29033（DefiLlama `/tvl/hyperliquid`）、`fees_30d` 125756177、`fees_1y` 926539150.69、`revenue_30d` 95727289、`revenue_1y` 704996551（四个和与上一条相同，末点仍是 2026-12-07 那个完整 UTC 日）、`non_circulating` 712131458.54。没取到的项：无。
- 2026-12-08T19:56:46Z · HYPE · `bash scripts/smoke.sh HYPE`（同一环境，家目录为临时目录；冒烟脚本改成在 next 给出 verify 时止步、之后照常打印事实表，这是改后的复跑，由维护者执行） · 走通：init → scope → market → fundamentals → fundamentals --done，next 给出 verify 后冒烟止步（论点阶段的核验要模型驱动 research，冒烟不覆盖），没有调用 research，facts 打印 47 行。这是第一次在实跑里碰到来源失败：CoinGecko 回 HTTP 429（同一天内连续跑了几次冒烟，免密钥请求被限流）。实际来源：`price_binance`、`btc_price_binance`、`change_24h` = Binance `/api/v3/ticker/24hr`；`price_coingecko` 与 `btc_price_coingecko` = `n.d.`，理由 `源不可用（HTTP 429）`；`market_cap`、`fdv`、`circ_supply`、`total_supply`、`max_supply`、`ath`、`ath_date`、`volume_24h` = CoinGecko `/api/v3/coins/{id}`（仍有响应）；`price_llama`、`btc_price_llama` = DefiLlama `coins.llama.fi/prices/current`；`closes` = Binance klines 76 根（CoinGecko 的日线没有取到）；`btc_closes` = Binance klines；`tvl`、四个费用与收入 = DefiLlama（同上一条）；`non_circulating` = 测算。那次的值：`price` 59.5884544375（Binance 59.63、DefiLlama 59.546908875 两个源得出，没有 `DISAGREE`）、`btc_price` 47613.195541125、`change_24h` 2.598%、`tvl` 7099916396.08999、`fees_30d` 125756177、`fees_1y` 926539150.69、`revenue_30d` 95727289、`revenue_1y` 704996551、`non_circulating` 712131458.54。没取到的项：CoinGecko 的两个现价与日线（429），连带的 `ret_90d`、`excess_90d`、`z_1d`（历史不足，现有 76 根，需要 91 根）、`pos_90d`（需要 90 根）、`high_200d` 与 `low_200d`（需要 200 根）。
- 2026-12-09T14:05:35Z · HYPE · `bash scripts/smoke.sh HYPE`（真实网络，无取数桩） · 退出 0，`DONE: 报告完成`；事实表 81 行、报告 10 章，临时目录已清理。核验按设计走「源不可用」，不调用 research；风险脚本登记 5 类固定发现和 2 类源不可用覆盖。实际来源：`price_binance`：Binance、`price_coingecko`：CoinGecko、`price_llama`：DefiLlama、`closes`：CoinGecko、`btc_closes`：Binance、`tvl`：DefiLlama、`fees_30d`：DefiLlama、`revenue_30d`：DefiLlama、`p01_market_cap`：CoinGecko。默认同业只有 Uniswap 入账；Aave、Lido 因 CoinGecko `/coins/markets` HTTP 429 未登记。事实表中 `n.d.` 项：无。冒烟内容与估值结果不构成投研结论。
- 2026-12-10T07:00:35Z · HYPE · `bash scripts/smoke.sh HYPE`（真实网络，无取数桩；改掉冒烟的 `supply_12m` 固定值之后） · 退出 0，`DONE: 报告完成`；事实表 107 行、报告 10 章，临时目录已清理。来源与上一条相同，三个默认同业（p01 uniswap、p02 aave、p03 lido）本次都登记上，没有 429。那次的值：`price` 62.91（Binance、CoinGecko、DefiLlama 三源）、`market_cap` 14 940 508 637（CoinGecko `/api/v3/coins/{id}`）、`tvl` 7 097 412 181.73（DefiLlama `/tvl/hyperliquid`）、`fees_30d` 126 300 433 与 `revenue_30d` 96 008 242（DefiLlama `/summary/fees` 两个口径）、`peer_median_mult_fees` 1.4234 倍（三个同业）；估值 `tp_method1` 8.41、`tp_method2` 39.86、`tp_divergence` 373.79%、`upside_base` −86.63%、评级草稿「减持」——冒烟固定内容，不是投研结论。没取到的项：无。
  - 同一次核查发现的问题（已修 `scripts/smoke.sh`）：同一天 06:58 那次冒烟以 `supply_12m = 1.1` 作固定值跑，两法目标价因此被 1.1 去除，印出 `tp_method1` 5 832 048 281 USD、`upside_base` 9 272 368 274%、评级「买入」。`supply_12m` 按 `references/valuation.md` 是「12 个月后的流通量，枚」，两法目标价的分母；固值改成 260 000 000（约为当时 `circ_supply` 237 558 928 的 1.09 倍），估值引擎本身未改，复跑后目标价与目标空间回到币价量级。离线 `bash tests/acceptance/r8_smoke.sh` 67 条断言全部通过。
- 2026-12-11T13:55:51Z · HYPE · `bash scripts/smoke.sh HYPE`（真实网络，无取数桩；公开仓库 HEAD `fa274b7` 上的第一次实跑，含同业 90 天窗口那组新键） · 退出 0，`DONE: 报告完成`；事实表 129 行、报告 10 章，临时家目录已清理；运行 `r001-20261211`。核验按设计走「核验源不可用」降级：打印「未独立核验」与安装 research 的提示，没有调用 research，主张停在校验列 `未独立核验`。来源：`price_binance`、`btc_price_binance`、`change_24h`、`btc_closes` = Binance；`price_coingecko`、`btc_price_coingecko`、`market_cap`、`fdv`、供应量、`ath`、`volume_24h`、`closes` = CoinGecko；`price_llama`、`btc_price_llama`、`tvl`、费用与收入 = DefiLlama；恐惧与贪婪 = Alternative.me。CoinGecko `/coins/markets` 对 aave 与 lido-dao 回 429（同日多次免密钥请求），两个同业由 CoinPaprika 备用源接上（`aave-new`、`ldo-lido-dao`），三家同业最终都登记成功（p01 uniswap、p02 aave、p03 lido），估值随之复算。那次的值：`price` 58.73、`btc_price` 46 578、`market_cap` 13 952 979 231、`change_24h` −7.7%、`closes` 200 点、`btc_closes` 1000 点、`fear_greed` 5 点（Extreme Fear；7 天前 6、30 天均值 11.17）、`peer_median_mult_fees` 2.2461 倍（三家，p03 离群）、`tp_method1` 7.90、`tp_method2` 53.25、`tp_divergence` 574.38%、`tp_base` 7.90、`upside_base` −86.56%、评级草稿「减持」——冒烟固定内容，不是投研结论。没取到的项：最终事实表里没有 `n.d.`；第一次估值在三家同业入账前跑，那批 `n.d.` 行被随后的估值复算覆盖。
