# W1_market — 行情

**目标：** 现价、市值、供应量、日线与 BTC 基准入账。  
**命令：** `bash scripts/crypto_research_ctl.sh market <运行编号>`  
**禁区：** 不跑 fundamentals、不 claim、不 peer。  
**验收：** 退出 0；现价有记录（否则闸门 3）。  
**回报：** 退出码；缺数/源不可用项短列表。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
