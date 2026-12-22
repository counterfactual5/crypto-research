# W_thesis_verify — 主张核验

**目标：** 经独立核验者轻档核验未核验主张并导入。  
**命令：** `bash scripts/crypto_research_ctl.sh verify <运行编号>`（建档/导入）；中间由宿主环境派发独立核验者——核验入口由 `CRYPTO_RESEARCH_RESEARCH` 指定，怎么派、派几个、怎么对账按它的说明做。  
**禁区：** 不跳过两票假装独立；核验入口不可用则接受「核验源不可用」降级。  
**验收：** `thesis_verify` 为 `ok` / `ok（非独立）` / 或源不可用降级文案。  
**回报：** thesis_verify 值；已确认主张编号。
