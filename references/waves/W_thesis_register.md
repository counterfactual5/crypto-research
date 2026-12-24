# W_thesis_register — 论点与路标

**目标：** 登记论点、证伪路标、可选催化，过论点闸门。  
**命令：** `thesis add` / `signpost add --thesis` / `catalyst add` / `thesis --done`  
**禁区：** 买入结论下勿把「通缩兑现」写成证伪门槛。`thesis add` 的 `--claims` 只挂真正支撑论点的「已确认」主张编号（逗号分隔），不挂无关编号凑数；`--text` 里的数字必须出自所引主张或事实，不自编数字。主账本若只有长段未核验，先回 `W_thesis_verify` 用主账本 `claim add` 补原子短主张并核验它，再在这里引用新编号。  
**验收：** 打印 `论点完成`。  
**回报：** 论点编号；路标编号。  
**锁：** ctl 若打印 `BUSY`，原样重跑同一条命令（见 `references/orchestration.md`）。
