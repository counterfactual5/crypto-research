# W3_risk — 风险

**目标：** 七类发现或覆盖行，过风险闸门。  
**命令：** `risk add` / `risk cover` / `risk --done`（文本带数字时用 `--facts` / `--claims` 点名来源）  
**禁区：** 不代写覆盖行；严重度只有 high|medium|low。  
**验收：** 打印 `风险完成`。  
**回报：** 七类状态摘要。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
