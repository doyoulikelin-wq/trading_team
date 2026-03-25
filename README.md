# Crypto Trading Pipeline

基于币安 API 的投研 + 因子分析 + 自动交易系统，由 ClawTeam 多 Agent 协作驱动。

---

## Agent Team 架构图

```
┌─────────────────────────────────────────────────────────────────────┐
│                         USER (Telegram)                             │
│                    审批策略 · 审批上线 · 紧急终止                      │
└────────┬───────────────────────┬────────────────────────┬───────────┘
         │ 方向指令               │ ✅/❌ 审批              │ 🚨 Kill
         ▼                       ▼                        ▼
┌─────────────────────────────────────────────────────────────────────┐
│                    WATCHER (notify-telegram.sh)                      │
│          Plan B 自动派发 · Telegram 通知 · 紧急告警转发               │
│                                                                     │
│  ┌──────────┐ auto  ┌──────────┐ review ┌──────────┐ review ┌──────┤
│  │researcher│──────▶│  quant   │───────▶│  coder   │───────▶│opera-│
│  │          │       │          │  gate  │          │  gate  │tor   │
│  └──────────┘       └──────────┘        └──────────┘        └──────┤
│                                                                     │
│  研究方向 A: BTC/ETH 量化分析                                        │
│  研究方向 B: 市场情绪驱动的 Crypto 策略                               │
└─────────────────────────────────────────────────────────────────────┘
         │                                                │
         ▼                                                ▼
┌─────────────────┐                          ┌────────────────────────┐
│   Binance API   │                          │   Kill Switch ⚡        │
│  Spot + Futures │                          │  scripts/kill-switch.sh│
│  Testnet first  │                          │  可独立执行，最高优先级  │
└─────────────────┘                          └────────────────────────┘
```

### Agent 职责

| Agent | 职责 | 产出 |
|-------|------|------|
| **researcher** | 市场调研 · 链上数据 · 社交情绪 · 费率分析 | `briefs/` |
| **quant** | 因子回测 · 信号生成 · 风险建模 · 夏普/回撤/胜率 | `strategies/` |
| **coder** | 交易 bot 实现 · Binance API 对接 · Kill Switch | `product/` |
| **operator** | 运维监控 · 仓位报告 · 紧急终止执行 | `logs/` + Telegram |

### 流转规则

| 事件 | 动作 | 需要用户审批？ |
|------|------|--------------|
| researcher 完成 | → 自动 spawn quant | ✖ |
| quant 完成回测 | → Telegram 推送回测指标 | ✔ 审批策略 |
| coder 完成 bot | → Telegram 推送代码摘要 | ✔ 审批上线 |
| operator 运行中 | → 每 4h Telegram 持仓报告 | ✖ |
| Kill Switch 触发 | → 立即平仓 + 告警 | ✖ 自动执行 |

---

## 研究方向

### 方向 A: BTC/ETH 量化分析
- BTC 和 ETH 的技术因子（动量、波动率、均值回归）
- 现货 + 合约组合策略
- 资金费率套利机会
- 链上指标（活跃地址、交易所净流入、大户动向）

### 方向 B: 市场情绪驱动策略
- Fear & Greed Index 拐点交易
- Twitter/Telegram 情绪分析 → 信号生成
- Funding Rate 极端值反转
- Open Interest 异动检测
- 山寨币板块轮动（AI/DeFi/L2 等叙事周期）

---

## 项目结构

```
crypto-trading/
├── TEAM_RULES.md          # 角色定义 · 风控参数 · 止损/止盈 · 安全规范
├── README.md              # 本文件
├── config/
│   └── credentials.example.env  # API key 模板（真实 key 不入 git）
├── briefs/                # researcher 产出：市场报告、因子假设
├── strategies/            # quant 产出：回测报告、信号规格
│   └── backtest/          # 回测代码和数据
├── product/               # coder 产出：交易 bot 代码
├── handoff/               # 角色间交接文档
├── logs/                  # 信息流日志、紧急终止日志
│   └── flow-log.md
├── scripts/
│   ├── notify-telegram.sh # Watcher 自动派发脚本
│   └── kill-switch.sh     # 紧急终止脚本（独立可执行）
└── skills/                # 各 Agent 经验记忆
    ├── researcher/knowledge.md
    ├── quant/knowledge.md
    ├── coder/knowledge.md
    └── operator/knowledge.md
```

---

## 风控参数

| 参数 | 现货 | 合约 |
|------|------|------|
| 单笔止损 | -5% | -2% |
| 单笔止盈 | +10% | +4% |
| 追踪止损 | -3% from peak | -1.5% from peak |
| 单日最大亏损 | -8% 总资产 | -5% 策略仓 |
| 最大回撤（触发 Kill Switch） | -15% 总资产 | -10% 策略仓 |
| 合约杠杆上限 | — | ≤5x（推荐 3x） |

## 费率（回测必扣）

| 类型 | 费率 |
|------|------|
| 现货 maker/taker | 0.1%（BNB 抵扣 0.075%） |
| 合约 maker | 0.02% |
| 合约 taker | 0.04% |
| 资金费率 | 每 8h 结算 |
| 滑点假设 | 0.05% |

---

## 各 Agent 数据来源

### Researcher — 市场调研

| 数据 | 来源 | 获取方式 |
|------|------|---------|
| K 线、ticker、funding rate | Binance 公开 REST API | 无需 key，直接 HTTP |
| 资金费率、爆仓、OI | [Coinglass](https://www.coinglass.com) | `openclaw browser` 打开网页 |
| TVL、链上资金流 | [DefiLlama](https://defillama.com) | `openclaw browser` |
| 链上查询（whale、交易所净流入） | [Dune Analytics](https://dune.com) | `openclaw browser` |
| 技术分析图表 | [TradingView](https://www.tradingview.com) | `openclaw browser` |
| 恐贪指数 | [Alternative.me](https://alternative.me/crypto/fear-and-greed-index/) | `openclaw browser` |
| 社交热度 | Twitter/X、CoinGecko trending | `openclaw browser` |
| 市场概览 | CoinGecko / CoinMarketCap | `openclaw browser` 或公开 API |

### Quant — 因子回测

| 数据 | 来源 | 获取方式 |
|------|------|---------|
| 历史 K 线（回测用） | Binance `/api/v3/klines` | Python `ccxt` 或 `python-binance`，无需 key |
| 历史 funding rate | Binance `/fapi/v1/fundingRate` | 公开 API |
| 回测计算 | 本地 pandas/numpy | 基于 researcher 的因子假设自建回测 |

> Quant 不用浏览器，纯 API + 本地计算。

### Coder — 交易 Bot 实现

| 数据 | 来源 | 获取方式 |
|------|------|---------|
| 实时行情 | Binance WebSocket | 市场数据流 + 用户数据流 |
| 下单 / 查仓位 / 查余额 | Binance REST API（需 key） | `config/credentials.env` |
| 信号规格 | quant 产出 `strategies/signal-spec.md` | 文件读取 |

> Coder 是唯一需要 API key 的角色（先 testnet）。

### Operator — 运维监控

| 数据 | 来源 | 获取方式 |
|------|------|---------|
| 仓位 / 余额 / PnL | 交易 bot 日志 + Binance API | bot 内置报告 |
| 实时行情可视化 | Binance 交易界面、TradingView | `openclaw browser` |
| 链上 / 合约监控 | [Coinglass](https://www.coinglass.com) | `openclaw browser` |

> 核心设计：本地 `openclaw browser` 让 agent 像人一样打开网页"看"数据，不需要付费 API。

---

## 快速开始

```bash
# 1. 配置 API key（先用 testnet）
cp config/credentials.example.env config/credentials.env
# 编辑填入你的 Binance testnet API key

# 2. 紧急终止（随时可用）
bash scripts/kill-switch.sh --reason "手动终止"
```

## 安全

- API key 存 `config/credentials.env`（已 .gitignore）
- 初始阶段强制使用 Binance Testnet
- Kill Switch 可独立执行，不依赖 bot 进程
- 所有下单操作全部有日志记录
- 合约下单前必须验证杠杆设置
