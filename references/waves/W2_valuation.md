# W2_valuation — 估值合成（F）

**目标：** 假设（含 supply_12m）、情景、测算、必要时裁定，过估值闸门。  
**命令：** `assumption add` / `scenario add` / `signpost --scenario` / `valuation` / `ruling` / `valuation --done`（`--done` 前可配合 `peer add`/`peer exclude`/`peer include` 调整样本并反复跑 `valuation` 重算确认）  
**禁区：** 无持币人路径勿硬凑第二法；有实质解锁却 supply≈circ 会被拒；supply_12m = 流通+净增发−销毁+计划解锁。**禁止**为凑 `n>=2` 加不可比同业（口径不可比用 `peer exclude --reason` 剔除）；**禁止**因目标价/评级/`n.d.` 不理想另起新运行重塞同业名单或乱换窗——`n.d.` 与「无法评级」都是合法结论。`valuation --done` 后样本与估值封盘（无 `reopen`，写入退出 3）。`ruling --reason` 先看两法实际目标价谁高谁低（报告会打脚本核对行）。外部合约审计字母评级（如 BB）不是估值评级，别写进评级。若短窗主窗偏离 365d 过大：365d 同业 `n365>=2` 时目标价记 `n.d.`，`n365<2` 时保留数值但 BRIEF 强制披露「不宜作强结论」。  
**验收：** 打印 `估值完成`（退出 0），随后 `wave` 推进到风险波次。  
**回报：** 主窗、目标价、评级；第二法是否 n.d.；被 `peer exclude` 的同业与原因（如有）；偏离警示（如有）。有 `peer exclude` 时第 5 章与 BRIEF 自动披露「排除前后对照」，有入样费用/收入倍数跨度 >10× 时自动披露跨度提示（n=2 含两家均值说明）——转述 `brief` 时不得删去。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
