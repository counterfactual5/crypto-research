# W0_scope — 范围

**目标：** 确认资产身份，写 `scope.tsv`。  
**命令：** `bash scripts/crypto_research_ctl.sh scope <运行编号> [--id <CoinGecko id>]`  
**禁区：** 不取行情、不登记主张。  
**验收：** `scope` 状态 `done`；多候选时退出 3 须用 `--id` 点名。  
**回报：** 运行编号、选定 id、一句身份说明。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
