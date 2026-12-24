# W4_report — 报告闸门

**目标：** 执行卡 + `report --done` 渲染 BRIEF（前置：风险 `done` 且第 1–7 章 `narrative` 已由 `W3_report_draft` 写齐；本包在 W4 起草完成之后单包派出）。  
**命令：** `execution set` / `report --done`（若 `--done` 报某章缺文字或占位错，先用 `narrative set` 修好对应章再重跑 `--done`）  
**禁区：** **绝不手写、创建或手改运行目录里的 `BRIEF.md` / `REPORT.md`**（手写文件过不了 `brief` 的账本重渲染逐字节比对与完成状态闸）。DONE 后聊天只准跑 `bash scripts/crypto_research_ctl.sh brief <运行编号>` 并原样贴它的标准输出（禁止直读磁盘 `BRIEF.md` 交付），不混过程日志。  
**验收：** `bash scripts/crypto_research_ctl.sh report <运行编号> --done` 打印 `报告完成` 且退出 0；随后 `bash scripts/crypto_research_ctl.sh wave <运行编号>` 输出 `WAVE: done`；再跑 `bash scripts/crypto_research_ctl.sh brief <运行编号>` 退出 0。  
**回报：** 报告完成状态与 `wave` 的 `WAVE: done` 结果（BRIEF 由驱动者用 `brief` 标准输出交付，不在回报里转贴手写摘要）。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
