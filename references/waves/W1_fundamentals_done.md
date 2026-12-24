# W1_fundamentals_done — 基本面闸门

**目标：** 三主题主张齐后过闸。  
**前置：** 行情 done；`claim` 已覆盖 inflation / unlocks / value_capture。  
**命令：** `bash scripts/crypto_research_ctl.sh fundamentals <运行编号> --done`  
**禁区：** 闸门不代写「检索范围内未发现」。  
**验收：** 打印 `基本面完成`；状态 `done`。  
**回报：** 退出码；点名的源不可用项。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
