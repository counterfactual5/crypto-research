# W_thesis_verify — 主张核验

**目标：** 经独立核验者轻档核验未核验主张并导入。  
**命令：** `bash scripts/crypto_research_ctl.sh verify <运行编号>`（建档/导入）；轻档在运行目录 `research/`。核验入口由 `CRYPTO_RESEARCH_RESEARCH` 指定：gather 之后先对该目录跑 `verify plan`，给每条待核验主张预留派发 id，再派两名独立核验者，票上 `RESEARCH_VOTER` 填该次预留的 `dN`，然后重跑本 ctl 的 `verify` 导入。  
**禁区：** 不跳过两票假装独立；不跳过 `verify plan` 就投票；核验入口不可用则接受「核验源不可用」降级。  
**验收：** `thesis_verify` 为 `ok` / `ok（非独立）` / 或源不可用降级文案。  
**回报：** thesis_verify 值；已确认主张编号。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
