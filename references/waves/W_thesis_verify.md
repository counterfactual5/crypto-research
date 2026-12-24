# W_thesis_verify — 主张核验

**目标：** 经独立核验者轻档核验未核验主张并导入。  
**命令：** `bash scripts/crypto_research_ctl.sh verify <运行编号>`（建档/导入）；轻档在运行目录 `research/`。核验入口由 `CRYPTO_RESEARCH_RESEARCH` 指定：把主账本待核验主张**逐字**登记进轻档并 gather 之后，先对该目录跑 `verify plan`，给每条待核验主张预留派发 id，再派两名独立核验者，票上 `RESEARCH_VOTER` 填该条主张预留的 `dN`；先在轻档目录跑 `verify done` 确认核验闸门通过，再重跑本 ctl 的 `verify` 导入。  
**怎么把主张放进轻档（关键，错这步必 0 匹配）：**
- 主账本 `claim list`（或 `claims.tsv`）第 3 列原文**逐字**作为轻档 `claim add <dir> <来源id> '<第 3 列原文>' '<引文>' central` 的主张文本（含 `$` 用单引号，有 `--note` 的连 `（备注：…）` 后缀一起带上）。不要登记 scout 自拟改写短句或英文翻译：主账本 `verify` 按 `export-refs` 文本与 `claims.tsv` 第 3 列逐字节比对，轻档 `c01` 不等于主账本 `c01`。
- 轻档核验名单只收 `central` 且最多 6 条：只放主结论/论点核心依赖的原子主张，先跑 `verify open` 核对上名单的是哪几条，不必把主账本所有 `未核验` 清零（论点闸门只看每条未撤回论点是否引用至少 1 条 `已确认` 主张）。
- 没装 research 或轻档 `export-refs` 报错（如未先 `verify done` 导致 `VERIFY GATE` 退出 3）会记 `源不可用（…）` 降级：先在轻档把票投完再导入，不要拿未完成的 `VERIFY GATE` 当源不可用往下走。  
- **两套 `claim add` 并排区分：** 主账本是 `bash scripts/crypto_research_ctl.sh claim <运行编号> add --topic <inflation|unlocks|value_capture> --text '<主张>' --source '<URL>'`（旗标；`unlocks` 加 `--date`）；轻档是 `bash <research_ctl.sh> claim add <运行目录>/research <sNN> '<第 3 列逐字原文>' '<页面原文引句>' central`（位置参数，无 `--topic`/`--text`）。`source add` 语法 `source add <dir> "<URL>" "<标题>" "<angle>" high`（回显 `taken s01`），`source fetch <dir> s01 primary`（第 3 参数是 `primary|secondary|blog|forum|unreliable|failed`）。
- **长段与短句不一致时：** 若主账本 `claims.tsv` 是一条多事实长段而轻档核验通过的是拆出的短句，`verify` 会判未匹配并打印「原因 cNN：」。合规做法是在 `thesis --done` 前用**主账本** `claim add` 把要用的原子短句追加进 `claims.tsv` 拿新编号，把这条短句原文逐字登记进轻档并核验，论点 `--claims` 引新短句编号（旧长段留作背景，主账本并存长段与短句是允许的）。被两票反驳（refuted）的主张不可硬改状态。
**`self` 自查通路（仅限无子代理能力或用户明确要求串行/不派子代理；允许理由见 `references/thesis.md` 第 8 条）：**
1. 确认轻档来源与主张已登记、`verify open` 看到要确认的上名单主张。
2. 在 `<运行目录>/research/docs/.local/research/plan.md`（`docs/.local/research/plan.md` 在轻档封印外）写一行 `派发不可用：<具体原因>`（全角冒号 `：`）。
3. 对同一轻档主张用 `RESEARCH_VOTER=self` 分别投第 1、2 两票（票号位置参数分别写 `1`、`2`，`upheld high` 须以真实证据为前提）：
   `RESEARCH_VOTER=self bash <research_ctl.sh> verify vote <运行目录>/research <轻档cid> '<主张回显>' 1 upheld high '<证据>'`（再把 `1` 改成 `2` 投第二票）。
4. 跑 `bash <research_ctl.sh> verify done <运行目录>/research`（退 0），再跑 `bash scripts/crypto_research_ctl.sh verify <运行编号>`。导入 `thesis_verify` 为 `ok（非独立）`，BRIEF/REPORT 自动披露 `核验未独立（驱动者自查）`，回报与最终交付不得简写成「核验 ok」。
**排错提示：** 主账本 `verify` 空导出会打印「轻档现状」与完整命令链，非空未匹配会打印「原因 cNN：」（区分未逐字登记/空白差异/refuted/unverifiable/非 central/超 6 条预算）；按原因去轻档修，别反复只刷主账本 `verify`。
**禁区：** 不跳过两票假装独立（独立通路必须两个不同 `dN`，`self` 仅限上面放宽条件）；不跳过 `verify plan` 就派 `dN` 投票（`self` 通路也先跑 `verify plan`）；不把 scout 改写句冒充主账本原文；**绝不手写或手改轻档账本文件**（`research/docs/.local/research/` 下的 `claims.tsv`、`votes.tsv`、`sources.tsv`、`fetch.tsv` 或伪造 `export-refs` 输出——只有 `plan.md` 可按上面格式写）；核验入口真不可用（未装 research 等）才接受「核验源不可用」降级，`VERIFY GATE` 未过先回轻档修。  
**验收：** `thesis_verify` 为 `ok` / `ok（非独立）` / 或源不可用降级文案；`核验未完成（…）`（含导出非空但主账本 **0 条**匹配）不算完成，`next`/`wave` 仍回本包重跑 `verify`。  
**回报：** thesis_verify 值；已确认主张编号；`verify` 列出的 `未核验账本主张（未匹配原文）` 编号及原因。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
