# W_thesis_verify — 主张核验

**目标：** 经独立核验者轻档核验未核验主张并导入。  
**命令：** `bash scripts/crypto_research_ctl.sh verify <运行编号>`（建档/导入）；轻档在运行目录 `research/`。核验入口由 `CRYPTO_RESEARCH_RESEARCH` 指定：把主账本待核验主张**逐字**登记进轻档并 gather 之后，先对该目录跑 `verify plan`，给每条待核验主张预留派发 id，再派两名独立核验者，票上 `RESEARCH_VOTER` 填该条主张预留的 `dN`；先在轻档目录跑 `verify done` 确认核验闸门通过，再重跑本 ctl 的 `verify` 导入。  
**怎么把主张放进轻档（关键，错这步必 0 匹配）：**
- 主账本 `claim list`（或 `claims.tsv`）第 3 列原文**逐字**作为轻档 `claim add <dir> <来源id> '<第 3 列原文>' '<引文>' central` 的主张文本（含 `$` 用单引号，有 `--note` 的连 `（备注：…）` 后缀一起带上）。不要登记 scout 自拟改写短句或英文翻译：主账本 `verify` 按 `export-refs` 文本与 `claims.tsv` 第 3 列逐字节比对，轻档 `c01` 不等于主账本 `c01`。
- 轻档核验名单只收 `central` 且最多 6 条：只放主结论/论点核心依赖的原子主张，先跑 `verify open` 核对上名单的是哪几条，不必把主账本所有 `未核验` 清零（论点闸门只看每条未撤回论点是否引用至少 1 条 `已确认` 主张）。
- 没装 research 或轻档 `export-refs` 报错（如未先 `verify done` 导致 `VERIFY GATE` 退出 3）会记 `源不可用（…）` 降级：先在轻档把票投完再导入，不要拿未完成的 `VERIFY GATE` 当源不可用往下走。  
**禁区：** 不跳过两票假装独立；不跳过 `verify plan` 就投票；不把 scout 改写句冒充主账本原文；核验入口真不可用则接受「核验源不可用」降级。  
**验收：** `thesis_verify` 为 `ok` / `ok（非独立）` / 或源不可用降级文案；`核验未完成（…）`（含导出非空但主账本 **0 条**匹配）不算完成，`next`/`wave` 仍回本包重跑 `verify`。  
**回报：** thesis_verify 值；已确认主张编号；`verify` 列出的 `未核验账本主张（未匹配原文）` 编号及原因。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
