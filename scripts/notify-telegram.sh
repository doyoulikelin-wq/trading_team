#!/bin/bash
# Crypto Trading Pipeline auto-dispatch + Telegram notification
# Called by: clawteam inbox watch crypto-trading --agent leader --exec ./scripts/notify-telegram.sh
#
# 方案 B: watcher 脚本自动流转
# - researcher "Done" → 自动 spawn quant
# - quant "Done" → 发 Telegram 通知等用户审批策略
# - coder "Done" → 发 Telegram 通知等用户审批上线
# - operator 告警 → 立即转发 Telegram
# - 其他消息 → 默认 Telegram 通知

BOT_TOKEN="8615063074:AAGaX9c12zAaa5ICxG788HBoO1gMgjbbetM"
CHAT_ID="6103474891"
PROJECT="/Users/maxlin/.openclaw/workspace/projects/crypto-trading"
CLAWTEAM="/Users/maxlin/.local/bin/clawteam"
LOG="${PROJECT}/logs/dispatch.log"

export PATH="/Users/maxlin/.local/bin:/Users/maxlin/.nvm/versions/node/v24.14.0/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

FROM="${CLAWTEAM_MSG_FROM}"
CONTENT="${CLAWTEAM_MSG_CONTENT}"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

log() { echo "[$TIMESTAMP] $1" >> "$LOG"; }
send_tg() {
  local text="${1:0:4000}"
  python3 -c "
import urllib.request, urllib.parse
data = urllib.parse.urlencode({'chat_id':'${CHAT_ID}','text':'''${text//\'/\'\\\'\'}'''}).encode()
try:
    urllib.request.urlopen(urllib.request.Request('https://api.telegram.org/bot${BOT_TOKEN}/sendMessage', data))
except: pass
" 2>/dev/null
}

mkdir -p "$(dirname "$LOG")"

# ─── 判断消息来源角色 ───
ROLE="$FROM"
if [ "$FROM" = "agent" ]; then
  # coder 检测（最具体，放最前）
  if echo "$CONTENT" | grep -qiE "bot|trading.*bot|product/|coder|部署|deploy|kill.?switch"; then
    ROLE="coder"
  # quant 检测
  elif echo "$CONTENT" | grep -qiE "backtest|回测|factor|因子|signal|sharpe|夏普|drawdown|回撤|策略"; then
    ROLE="quant"
  # operator 检测
  elif echo "$CONTENT" | grep -qiE "monitor|监控|仓位|position|PnL|kill.?switch|emergency|紧急|operator"; then
    ROLE="operator"
  # researcher 检测（最宽泛，放最后）
  elif echo "$CONTENT" | grep -qiE "research|调研|brief|market|市场|链上|on.?chain|sentiment|情绪"; then
    ROLE="researcher"
  fi
fi

log "MSG: from=${FROM} role=${ROLE} content=${CONTENT:0:80}"

# ─── 紧急告警（最高优先级）───
if echo "$CONTENT" | grep -qiE "EMERGENCY|紧急终止|kill.?switch.*trigger|爆仓|liquidat"; then
  log "EMERGENCY: forwarding alert immediately"
  send_tg "🚨🚨🚨 [crypto-trading] 紧急告警

${CONTENT}

⚡ 如需手动终止: bash ${PROJECT}/scripts/kill-switch.sh"
  exit 0
fi

# ─── Coder 完成 → 发通知等用户审批上线（关键审核点）───
if echo "$ROLE" | grep -qi "coder" && echo "$CONTENT" | grep -qiE "Done|completed|完成"; then
  log "REVIEW-GATE: coder done, sending review notification for go-live approval"

  HANDOFF=""
  if [ -f "${PROJECT}/handoff/coder-to-operator.md" ]; then
    HANDOFF=$(head -25 "${PROJECT}/handoff/coder-to-operator.md")
  fi

  PRODUCT_FILES=$(find "${PROJECT}/product" -type f -name "*.py" -o -name "*.sh" -o -name "*.json" -o -name "*.md" 2>/dev/null | sed "s|${PROJECT}/||g" | head -15)

  send_tg "🔍 [crypto-trading] Coder 完成交易 Bot，等待上线审批

📦 产出文件:
${PRODUCT_FILES}

📋 交接摘要:
${HANDOFF}

---
⚠️ 这是策略上线的最终确认！
✅ 回复 biglin \"确认上线\" 启动 operator
❌ 回复修改意见让 coder 返工"
  exit 0
fi

# ─── Quant 完成 → 发通知等用户审批策略 ───
if echo "$ROLE" | grep -qi "quant" && echo "$CONTENT" | grep -qiE "Done|completed|完成"; then
  log "REVIEW-GATE: quant done, sending strategy review notification"

  FACTOR_REPORT=""
  if [ -f "${PROJECT}/strategies/factor-report.md" ]; then
    FACTOR_REPORT=$(head -30 "${PROJECT}/strategies/factor-report.md")
  fi

  send_tg "🔍 [crypto-trading] Quant 完成策略回测，等待审批

📊 回测报告摘要:
${FACTOR_REPORT}

---
✅ 回复 biglin \"策略确认\" 启动 coder 实现
❌ 回复修改意见让 quant 调整"
  exit 0
fi

# ─── Researcher 完成 → 自动 spawn quant ───
if echo "$ROLE" | grep -qi "researcher" && echo "$CONTENT" | grep -qiE "Done|completed|完成"; then
  log "DISPATCH: researcher done, looking for pending quant task"

  QUANT_TASK=$("$CLAWTEAM" task list crypto-trading 2>/dev/null | grep -B1 "quant" | grep "pending" -i | awk '{print $2}' | head -1)

  if [ -z "$QUANT_TASK" ]; then
    QUANT_TASK=$("$CLAWTEAM" task list crypto-trading --format json 2>/dev/null | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    tasks = data if isinstance(data, list) else data.get('tasks', [])
    for t in tasks:
        if t.get('status') == 'pending' and t.get('owner') == 'quant':
            print(t['id'][:8])
            break
except: pass
" 2>/dev/null)
  fi

  if [ -n "$QUANT_TASK" ]; then
    log "DISPATCH: spawning quant for task ${QUANT_TASK}"
    tmux kill-window -t quant 2>/dev/null

    "$CLAWTEAM" spawn tmux openclaw \
      -t crypto-trading \
      -n quant \
      --task "${QUANT_TASK}" \
      -w \
      --repo "${PROJECT}" \
      2>> "$LOG"

    if [ $? -eq 0 ]; then
      log "DISPATCH: quant spawned successfully"
      send_tg "🤖 [crypto-trading] 自动流转
✅ Researcher 完成市场调研
→ 已自动 spawn quant (task: ${QUANT_TASK})
⏳ Quant 开始因子回测..."
    else
      log "DISPATCH: quant spawn FAILED"
      send_tg "⚠️ [crypto-trading] 自动 spawn quant 失败
请手动检查: clawteam board show crypto-trading"
    fi
  else
    log "DISPATCH: no pending quant task found"
    send_tg "📬 [crypto-trading] Researcher 完成
但未找到 pending 的 quant 任务
${CONTENT}"
  fi
  exit 0
fi

# ─── Operator 状态报告（定期推送，不中断）───
if echo "$ROLE" | grep -qi "operator" && echo "$CONTENT" | grep -qiE "report|报告|status|持仓|PnL"; then
  log "REPORT: operator status update"
  send_tg "📊 [crypto-trading] Operator 持仓报告

${CONTENT}"
  exit 0
fi

# ─── 默认：所有其他消息转发到 Telegram ───
log "NOTIFY: ${FROM} → leader: ${CONTENT:0:80}"
send_tg "📬 [crypto-trading] ${FROM} → leader:
${CONTENT}"
