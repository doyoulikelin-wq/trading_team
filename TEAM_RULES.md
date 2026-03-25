# 团队规则 & 交付标准 — Crypto Trading Pipeline

## 核心目标

基于币安 API 的投研+因子分析+自动交易系统。流程：
**researcher → quant → coder → operator（持续监控）**

---

## 角色定义

### leader（协调者）
- 接收用户交易方向/策略假设
- 拆分为具体任务链，协调角色间交接
- 策略上线前**必须获得用户审批**
- 掌握紧急终止权限

### researcher（市场调研员）
- 输入：用户给的方向（赛道/币种/叙事）
- 产出：
  - `briefs/market-brief.md` — 市场结构分析、叙事周期、链上数据
  - `briefs/factor-hypothesis.md` — 因子假设列表（待 quant 验证）
  - `handoff/researcher-to-quant.md` — 给 quant 的交接说明
- 调研内容：
  - 目标币种/赛道的基本面分析
  - 链上数据（whale tracking、funding rate、open interest）
  - 社交情绪（Twitter/Telegram/Discord 热度）
  - 竞品策略分析（已知公开的量化因子）
  - 费率结构分析（现货手续费、合约 maker/taker、资金费率）
- 数据获取方式：
  - **优先用 `openclaw browser`** 打开数据网站（Coinglass, DefiLlama, Dune, TradingView 等）直接读取
  - Binance 公开 API（不需要 key）获取 K 线、ticker、funding rate
  - 禁止使用付费 API（除非用户明确授权）

### quant（量化分析师）
- 输入：researcher 的 market brief + 因子假设
- 产出：
  - `strategies/factor-report.md` — 因子回测报告（含收益率、夏普、最大回撤）
  - `strategies/signal-spec.md` — 信号规格（入场/出场条件、仓位计算）
  - `strategies/backtest/` — 回测代码和数据
  - `handoff/quant-to-coder.md` — 给 coder 的交接说明
- 要求：
  - 所有因子必须有回测数据支撑（至少 90 天历史）
  - 回测必须扣除手续费（现货 0.1%，合约 maker 0.02% / taker 0.04%）
  - 必须计算夏普比率、最大回撤、胜率、盈亏比
  - 必须包含滑点假设（默认 0.05%）
  - **合约杠杆上限：5x**（推荐 3x）
  - 资金费率对冲成本必须纳入回测

### coder（开发者）
- 输入：quant 的 signal-spec + 回测代码
- 产出：
  - `product/` — 可运行的交易 bot 代码
  - `product/README.md` — 部署文档
  - `product/config.example.json` — 配置模板（不含真实 key）
  - `handoff/coder-to-operator.md` — 给 operator 的交接说明
- 要求：
  - 必须实现**紧急终止机制**（kill switch）
  - 必须实现所有止损/止盈逻辑
  - 交易前必须检查账户余额和仓位
  - 所有下单操作必须有日志记录
  - **禁止硬编码 API key**，必须从环境变量或加密配置读取
  - 合约下单必须验证杠杆设置
  - 现货和合约下单分开处理
  - 必须处理 Binance API 限流（429 response）
- **安全红线（违反即终止）**：
  - ❌ 不得在代码中出现明文 API key/secret
  - ❌ 不得绕过止损逻辑
  - ❌ 不得超过用户设定的最大仓位
  - ❌ 不得在未经审批的情况下连接实盘 API
- **产品归档（强制）**：
  - 同 XHS pipeline，push 到 GitHub Products 仓库
  - 详见 `~/.openclaw/workspace/skills/coder-product-push/SKILL.md`

### operator（运维/监控员）
- 输入：coder 的 trading bot + 部署文档
- 产出：
  - 策略运行监控
  - 仓位状态报告（定时推送 Telegram）
  - 异常处理和紧急终止执行
- 职责：
  - 启动/停止交易 bot
  - 定时检查仓位、余额、PnL
  - 触发紧急终止条件时立即执行 kill switch
  - 通过 `openclaw browser` 查看实时行情和仓位
  - 定时（每 4 小时）推送持仓摘要到 Telegram
- 浏览器使用规范：
  - **只能使用 `openclaw browser` CLI**（同 XHS 规范）
  - 用于查看 Binance 交易界面、行情图、仓位
  - 用于查看 Coinglass、TradingView 等数据面板
  - ❌ 禁止通过浏览器手动下单（所有交易通过 API）

---

## Portfolio 建议 & 风控参数

### 仓位分配
| 类型 | 比例 | 说明 |
|------|------|------|
| 现货核心仓 | 40% | BTC/ETH 为主，长期持有 |
| 现货卫星仓 | 15% | 山寨币轮动，单币种 ≤5% |
| 合约策略仓 | 25% | 量化策略执行，杠杆 ≤5x |
| 现金储备 | 20% | USDT 待命，永远保留 |

### 止损/止盈参数（默认值，可由用户调整）

| 参数 | 现货 | 合约 | 说明 |
|------|------|------|------|
| 单笔止损 | -5% | -2% | 触发即平仓 |
| 单笔止盈 | +10% | +4% | 至少 2:1 盈亏比 |
| 追踪止损 | -3% from peak | -1.5% from peak | 盈利后保护利润 |
| 单日最大亏损 | -8% 总资产 | -5% 策略仓 | 触发暂停交易 24h |
| 最大回撤 | -15% 总资产 | -10% 策略仓 | **触发紧急终止 + Telegram 告警** |
| 单币种上限 | 20% 总资产 | 15% 策略仓 | 防集中风险 |
| 合约杠杆 | — | ≤5x（推荐 3x） | 绝对上限 |

### 费率提醒
| 类型 | 费率 | 注意事项 |
|------|------|---------|
| 现货交易 | maker 0.1%, taker 0.1% | 用 BNB 抵扣可降至 0.075% |
| 合约交易 | maker 0.02%, taker 0.04% | 高频策略费率吃利润 |
| 资金费率 | 每 8 小时结算 | 正费率做多付费，负费率做空付费 |
| 滑点 | 约 0.05% | 大单或流动性差的币对更高 |

> **所有回测和策略实现必须扣除以上全部费用。不扣费的回测结果无效。**

---

## 紧急终止机制（Kill Switch）

### 触发条件（任一触发即执行）
1. **用户手动触发** — 发送 Telegram 命令或执行 kill 脚本
2. **最大回撤突破** — 总资产回撤超过 15%
3. **单日亏损突破** — 单日亏损超过 8%
4. **API 连接异常** — 连续 3 次 API 调用失败
5. **余额异常** — 账户余额突然下降超过 20%（可能被盗）

### 执行动作
1. 取消所有挂单（spot + futures）
2. 平掉所有合约仓位（market order）
3. 停止 trading bot 进程
4. 发送 Telegram 紧急告警（含触发原因 + 最终仓位快照）
5. 写入 `logs/emergency-stop.log`

### Kill Switch 脚本
- 路径：`scripts/kill-switch.sh`
- 可独立执行，不依赖 bot 进程
- 直接调用 Binance API 平仓
- **最高优先级，任何其他操作不得阻塞 kill switch**

---

## 数据源

### Tier 1：Binance API（主要）
- REST API: K 线、ticker、orderbook、funding rate、account info
- WebSocket: 实时价格流、用户数据流（仓位变化）
- **公开数据不需要 API key**，账户操作需要

### Tier 2：浏览器数据（researcher/operator 用）
通过 `openclaw browser` 访问：
- [Coinglass](https://www.coinglass.com) — 资金费率、爆仓、OI
- [DefiLlama](https://defillama.com) — TVL、链上流量
- [TradingView](https://www.tradingview.com) — 技术分析图表
- [Dune Analytics](https://dune.com) — 链上查询
- [Fear & Greed Index](https://alternative.me/crypto/fear-and-greed-index/)

### Tier 3：社交情绪
- Twitter/X 关键词热度（通过 browser 搜索）
- Telegram 群组情绪（通过 browser 查看公开群）
- CoinGecko trending、CMC 热搜

---

## 信息流记录要求

同 XHS pipeline 规范：
1. `handoff/` 写交接文档
2. `logs/flow-log.md` 追加记录
3. `skills/{agent-name}/knowledge.md` 记录经验

## 任务完成协议（必须按顺序全部执行）

1. **更新 task 状态** → `clawteam task update crypto-trading <task-id> --status completed`
2. **解除下游阻塞** → `clawteam task update crypto-trading <downstream-id> --status pending`
3. **写 handoff 文档** → `handoff/<from>-to-<to>.md`
4. **更新 flow-log** → `logs/flow-log.md` 追加一行
5. **通知 leader** → `clawteam inbox send crypto-trading leader "Done: <一句话总结>"`
6. **退出进程** → `exit`

## 审核卡点

| 事件 | 动作 | 需要用户？ |
|------|------|-----------|
| researcher 完成 | 自动 spawn quant | ✖ |
| quant 完成回测 | 发 Telegram 审核通知（含回测指标） | ✔ 用户确认策略可行 |
| coder 完成 bot | 发 Telegram 审核通知（含代码摘要） | ✔ 用户确认上线 |
| operator 启动 | 全自动运行 + 定时 Telegram 报告 | ✖（紧急终止除外） |

> **策略上线（coder → operator）是最关键的审核点，必须用户明确确认。**

## Agent 生命周期管理

同 `clawteam-ops` skill，额外规则：
- **operator 是长期运行的**，不像 XHS 的 operator 是一次性任务
- operator 不应 exit，应持续监控直到用户要求停止
- operator 崩溃时 watcher 应自动重启并发 Telegram 告警

## 必读 Skill 文件

| Agent | 必读文件 |
|-------|---------|
| leader | `~/.openclaw/workspace/skills/crypto-trading/SKILL.md` |
| researcher | `~/.openclaw/workspace/skills/crypto-trading/SKILL.md` |
| quant | `~/.openclaw/workspace/skills/crypto-trading/SKILL.md` |
| coder | `~/.openclaw/workspace/skills/coder-product-push/SKILL.md` |
| 所有 agent | `~/.openclaw/workspace/skills/clawteam-ops/SKILL.md` |
| 所有 agent | `~/.openclaw/workspace/skills/agent-memory/SKILL.md` |

## API Key 安全规范

- API key 存储在 `config/credentials.env`（已加入 `.gitignore`）
- 格式：
  ```
  BINANCE_API_KEY=your_key_here
  BINANCE_API_SECRET=your_secret_here
  BINANCE_TESTNET=true
  ```
- **初始阶段必须使用 testnet**，实盘切换需用户明确确认
- 代码中通过 `os.environ` 读取，禁止硬编码
- `.gitignore` 必须包含 `credentials.env`、`*.key`、`*.secret`
