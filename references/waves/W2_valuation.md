# W2_valuation — 估值合成（F）

**目标：** 假设（含 supply_12m）、情景、测算、必要时裁定，过估值闸门。  
**命令：** `assumption add` / `scenario add` / `signpost --scenario` / `valuation` / `ruling` / `valuation --done`（`--done` 前可配合 `peer add`/`peer exclude`/`peer include` 调整样本并反复跑 `valuation` 重算确认）  
**禁区：** 无持币人路径勿硬凑第二法；有实质解锁却 supply≈circ 会被拒；supply_12m = 流通+净增发−销毁+计划解锁；`holder_share` 的 `assumption add` **必须带 `--tier <A|B|C|D>`**（缺或非法退出 2）。**禁止**为凑 `n>=2` 加不可比同业（口径不可比用 `peer exclude` 并给齐 `--reason-code`、证据与 `--reason` 剔除）；**禁止**因目标价/评级/`n.d.` 不理想另起新运行重塞同业名单或乱换窗——`n.d.` 与「无法评级」都是合法结论。`valuation --done` 后样本与估值封盘（无 `reopen`，写入退出 3）。`ruling --reason` 先看两法实际目标价谁高谁低（报告会打脚本核对行）。外部合约审计字母评级（如 BB）不是估值评级，别写进评级。若短窗主窗偏离 365d 过大：365d 同业 `n365>=2` 时目标价记 `n.d.`，`n365<2` 时保留数值但 BRIEF 强制披露「不宜作强结论」。  
**两个必用新参数的完整写法（细节与理由见 `references/valuation.md`）：**  
1. 口径排除（`--done` 前、论点完成后；`include` 恢复时不带 `--reason-code`/`--facts`/`--claims`）：  
   `bash scripts/crypto_research_ctl.sh peer <运行编号> exclude --peer <p01> --reason-code <yield_interest|gross_vs_burn|subsidy|double_count|other> --facts <已存在事实key，逗号分隔> --claims <已存在主张id> --reason "<具体不可比原因>"`（`--facts` 与 `--claims` 至少给一个；码必须五选一；`other` 额外要求原因去空白 ≥20 字并在报告标 `兜底待人工复核`；缺项退出 2、引用不存在或理由空退出 1）。  
2. 分配比例假设（分母钉死为本运行主窗已入账 `revenue_base` 中流向持币人的比例，不是金库占比、不拿未入账链下收入稀释）：  
   `bash scripts/crypto_research_ctl.sh assumption <运行编号> add --key holder_share --value <0-100> --tier <A|B|C|D> --basis "<价值捕获机制依据>" --evidence <事实key或主张id>`  
   闭区间档位：`A` 合约硬约束 75–100；`B` 承诺比例但可调 40–75；`C` 纯自由裁量 10–40；`D` 无捕获路径 0（75、40 两端点重叠算区间内）。**偏离区间是软约束：照样退出 0 不拒写、不改目标价，但 `valuation` 会写 `valuation_holder_share_tier=warn`，BRIEF 结论/必须知道和第 5 章强制披露，转述 brief 不得删。** 改 `--tier` 或 `holder_share` 数值后必须重跑 `valuation` 再 `--done`（否则 `--done` 报未重算退出 3）。  
**验收：** 打印 `估值完成`（退出 0），随后 `wave` 推进到风险波次。  
**回报：** 主窗、目标价、评级；第二法是否 n.d.；被 `peer exclude` 的同业与理由码/原因（如有）；`holder_share` 所选 `--tier` 及是否触发档位偏离提示（如有）；偏离警示（如有）。有 `peer exclude` 时第 5 章与 BRIEF 自动披露「排除前后对照」与理由码，有入样费用/收入倍数跨度 >10× 时自动披露跨度提示（n=2 含两家均值说明）——转述 `brief` 时不得删去。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
