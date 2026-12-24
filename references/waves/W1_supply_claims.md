# W1_supply_claims — 供给主张（C）

**目标：** 登记通胀与解锁主张（带来源）。  
**命令：**  
`claim <运行> add --topic inflation --text "…" --source "…"`  
`claim <运行> add --topic unlocks --text "…" --source "…" [--date YYYY-MM]`  
确无检索无获：`--text 检索范围内未发现`。  
**禁区：** 不编造解锁表；不把金库余额写成持币人现金流。  
**验收：** 两主题各至少一条。  
**回报：** 主张编号；是否实质解锁（影响日后 supply_12m）。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
