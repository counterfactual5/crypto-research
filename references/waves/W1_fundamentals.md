# W1_fundamentals — 基本面脚本

**目标：** 登记 llama slug（若缺）、取 TVL/费用/收入、算差额。  
**命令：** `bash scripts/crypto_research_ctl.sh fundamentals <运行编号> [--llama <slug> --basis "<依据>"]`  
**禁区：** 本包不 `--done`（主张另包）；不改行情。  
**验收：** 退出 0；状态到 `script`（或已有 slug 时照常）。  
**回报：** slug、主要费用/收入键是否有值或 n.d.。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
