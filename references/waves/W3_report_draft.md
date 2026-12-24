# W3_report_draft — 报告章起草

**目标：** 用 `{{facts:…}}` / `{{judgments:…}}` 占位写 narrative；可与风险构思并行。  
**命令：** `narrative set --chapter <1-7> --text "…"`  
**禁区：** 不手写数字；不手写或直接创建运行目录的 `REPORT.md`/`BRIEF.md` 文件（报告与 BRIEF 只能由脚本从账本渲染）；`--done` 须等风险 done（本包不跑 report --done）。  
**验收：** 1–7 章有草稿即可；闸门在 W4。  
**回报：** 已写章节号。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
