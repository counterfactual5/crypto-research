# crypto-research

给 coding agent 用的加密资产投研 skill：对用户点名的代币或协议走完 范围 → 行情 → 基本面 → 论点 → 估值 → 风险 → 报告 七个带闸门的阶段，产出一份中文投研报告和一张执行卡。

- 账本带封条，只由 `scripts/crypto_research_ctl.sh` 写；手改账本会被判为篡改（退出 12）。
- 闸门全在 bash + perl 里，退出码就是结论：`3` 未完成、`12` 不可信、`1` 拒绝。
- 数字只经脚本入账，报告里每个数字都写得出它的来源、端点与取数时间；缺的数据记 `n.d.` 与理由，不补 0。
- 报告与账本词汇是中文。

## 安装

```bash
git clone https://github.com/counterfactual5/crypto-research.git ~/.agents/skills/crypto-research
```

目录名必须是 `crypto-research`：宿主按 skill 名找它。

可选：装上 [research](https://github.com/counterfactual5/research)（`git clone https://github.com/counterfactual5/research.git ~/.agents/skills/research`）。论点阶段的核验交给它：每条主张由独立的核验者试图反驳，没被推翻才算已确认。没装也能跑完，此时待核验的主张标「未独立核验」，报告第 9 章写明。

## 依赖

- macOS 或 Linux，bash 3.2+、perl 5（只用核心模块 JSON::PP、Digest::SHA）、curl
- 由宿主里的 agent 照 `next` 给出的命令逐条执行；模型自己的判断经命令登记进账本
- 取数用免密钥的公开接口：CoinGecko、Binance、DefiLlama、Alternative.me、Hyperliquid info；按固定优先级换源，实际来源逐条入账

## 用法

唯一入口是 `scripts/crypto_research_ctl.sh`：

```bash
bash scripts/crypto_research_ctl.sh init "<问题原话>" --asset <ticker>
bash scripts/crypto_research_ctl.sh wave <运行编号>   # 优先：READY 包可并行派 subagent；见 references/orchestration.md
bash scripts/crypto_research_ctl.sh next <运行编号>   # 或单条/双条 NEXT: 提示，走到 DONE: 报告完成
```

启动与各阶段见 [SKILL.md](SKILL.md) 与 `references/`。`docs/` 是维护者本地的规格与设计笔记，不随仓库发布。编排波次见 [orchestration.md](references/orchestration.md)。运行目录默认在仓库下的 `workspace/`，可用环境变量 `CRYPTO_RESEARCH_HOME` 改；报告在运行目录的 `REPORT.md`。

## 测试

```bash
make verify                 # lint + 单元用例 + 验收探针，全部离线
bash scripts/smoke.sh HYPE  # 联网冒烟，不在验证链里；历次实跑记在 [SMOKE.md](SMOKE.md)
```

## 免责声明

本工具输出的研究记录、估值、评级与目标价仅供研究参考，不构成投资建议（报告末尾亦固定印有「研究记录，不构成投资建议」）；仓位与交易决策由使用者自行决定并承担风险。

## 许可证

MIT，全文见 [LICENSE](LICENSE)。
