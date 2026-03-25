# Crypto Trading Pipeline

基于币安 API 的投研+因子分析+自动交易系统。

## 角色

| Agent | 职责 |
|-------|------|
| researcher | 市场调研、链上数据、情绪分析 |
| quant | 因子回测、信号生成、风险建模 |
| coder | 实现交易 bot、API 对接 |
| operator | 运维监控、仓位报告、紧急终止 |

## 流程

researcher → quant → coder → operator（持续监控）

## 关键路径

- 策略回测: `strategies/`
- 交易 bot: `product/`
- 紧急终止: `scripts/kill-switch.sh`
- 风控参数: `TEAM_RULES.md`

## 安全

- API key 存 `config/credentials.env`（不入 git）
- 初始阶段强制 testnet
- Kill switch 可随时独立执行
