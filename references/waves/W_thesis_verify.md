# W_thesis_verify — 主张核验

**目标：** 经 research 轻档核验未核验主张并导入。  
**命令：** `bash scripts/crypto_research_ctl.sh verify <运行编号>`（建档/导入）；中间在 research 内 gather + 两名独立核验者（`RESEARCH_VOTER=dN`）。  
**禁区：** 不跳过两票假装独立；没装 research 则接受「核验源不可用」降级。  
**验收：** `thesis_verify` 为 `ok` / `ok（非独立）` / 或源不可用降级文案。  
**回报：** thesis_verify 值；已确认主张编号。
