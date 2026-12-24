# W2_valuation — 估值合成（F）

**目标：** 假设（含 supply_12m）、情景、测算、必要时裁定，过估值闸门。  
**命令：** `assumption add` / `scenario add` / `signpost --scenario` / `valuation` / `ruling` / `valuation --done`  
**禁区：** 无持币人路径勿硬凑第二法；有实质解锁却 supply≈circ 会被拒；supply_12m = 流通+净增发−销毁+计划解锁。  
**验收：** 打印 `估值完成`。  
**回报：** 主窗、目标价、评级；第二法是否 n.d.。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
