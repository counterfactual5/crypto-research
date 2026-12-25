# W2_peer_add — 同业薄取数（E₂）

**目标：** 按短名单 `peer add`（市值/费用/收入/持币人收入/TVL），不对竞品跑全流水线。  
**命令：** `peer <运行> add --coingecko <id> --llama <slug> --basis "<依据>"`（可多组；429 可加 `--paprika`）；样本排除/恢复：`peer <运行> exclude --peer <p01或id或slug> --reason "<口径不可比原因>"` / `peer <运行> include --peer <p01或id或slug>`（仅 `valuation --done` 前可用）  
**禁区：** 主体自己不是同业；不另开竞品 A–G；不在本波重开选题（机制匹配已在 W1）。**禁止为凑 `n>=2` 把费用机制/会计边界不可比的协议硬塞进样本**：已登记但发现口径不可比的用 `peer exclude --reason-code <yield_interest|gross_vs_burn|subsidy|double_count|other> (--facts <key> | --claims <id>，至少一个) --reason "<具体原因>"` 移出倍数样本（留单家展示并标「未入样」，缺参数退出 2）；剔除后 `n<2` 就接受 `n.d.` / `无法评级`，不硬凑。也禁止因估值结果不理想另起新运行重塞同业名单。所有样本调整与重跑 `valuation` 在 `valuation --done` 前完成；`--done` 后 `peer add/exclude/include` 一律退出 3。批量 `add` 有多个坏 id 时会一次列出全部问题项，修完再整批重提。  
**依据写法：** `--basis` 只写机制与会计边界（如按量销毁、订阅回购），不写「收入侧为 0」这类随窗口或当次取数成败变化的数值断言；无响应重试后仍失败的记 `n.d.`。  
**NOTE：** 短名单已按费用机制 / 会计边界选过；若某同业收入为 0/`n.d.`，在回报里点名（中位样本可能变薄；TVL 为 0 若是提供方口径原值如实说明，不自编解释）。  
**验收：** `peers.tsv` 登记完成（或口径排除后有效同业 `n<2` 已如实记录，走 `n.d.` 路径）。  
**回报：** 同业编号列表；失败 id；收入/`n.d.` 的同业一句。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
