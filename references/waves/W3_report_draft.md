# W3_report_draft — 报告章起草

**目标：** 风险 `risk done` 之后，用 `{{facts:…}}` / `{{claims:…}}` / `{{judgments:…}}` 占位写齐第 1–7 章 narrative（本包由 `wave` 在风险 done 且草稿未齐时单包派出，不与风险或其他包并行）。  
**命令：** `narrative <运行编号> set --chapter <1-7> --text "…"`（每写一章跑一次 ctl 登记一章）  
**禁区：** 不手写带单位数字（用占位引用）；占位符前后写清中文指标名/主语，不要多个裸占位连排（如写「Beta {{facts:beta_90d}}」而非「{{facts:beta_90d}} {{facts:corr_90d}}」），正文里也不写裸 `365 [测算]` 这类无标签碎片；`--text` 必须**单行**、无制表符、无换行（多行会被拒）；风险 done 前不要跑 `narrative`（含 `list`，都会被闸拒绝，遇到拒绝说明还没到起草波次，不要反复重试或写占位文件绕过）；不手写或直接创建运行目录的 `REPORT.md`/`BRIEF.md`；不跑 `execution set` 与 `report --done`（留给下一包 `W4_report`）。  
**验收：** `narrative.tsv` 第 1–7 章全部有非空草稿；随后 `bash scripts/crypto_research_ctl.sh wave <运行编号>` 的 `READY:` 变为 `W4_report`。  
**回报：** 已写章节号列表与 `wave` 的最新 `READY` 行。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
