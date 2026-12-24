# W4_report — 报告闸门

**目标：** 执行卡 + `report --done` 渲染 BRIEF。  
**命令：** `execution set` / `report --done`  
**禁区：** DONE 后聊天只贴 BRIEF，不混过程日志。  
**验收：** 打印 `报告完成`；BRIEF 存在。  
**回报：** BRIEF 路径。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
