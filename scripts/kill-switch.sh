#!/bin/bash
# ============================================
# EMERGENCY KILL SWITCH — Crypto Trading
# ============================================
# 紧急终止所有交易活动
# 可独立执行，不依赖 bot 进程
# 用法: bash scripts/kill-switch.sh [--reason "原因"]
#
# 执行动作:
# 1. 取消所有挂单 (spot + futures)
# 2. 平掉所有合约仓位 (market order)
# 3. 停止 trading bot 进程
# 4. 发送 Telegram 紧急告警
# 5. 写入 emergency-stop.log

set -euo pipefail

PROJECT="/Users/maxlin/.openclaw/workspace/projects/crypto-trading"
LOG="${PROJECT}/logs/emergency-stop.log"
BOT_TOKEN="8615063074:AAGaX9c12zAaa5ICxG788HBoO1gMgjbbetM"
CHAT_ID="6103474891"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

# 解析参数
REASON="${2:-Manual trigger}"
if [ "${1:-}" = "--reason" ] && [ -n "${2:-}" ]; then
  REASON="$2"
fi

mkdir -p "$(dirname "$LOG")"

log() {
  echo "[$TIMESTAMP] $1" | tee -a "$LOG"
}

send_tg() {
  python3 -c "
import urllib.request, urllib.parse
data = urllib.parse.urlencode({
    'chat_id': '${CHAT_ID}',
    'text': '''$1'''
}).encode()
try:
    urllib.request.urlopen(urllib.request.Request(
        'https://api.telegram.org/bot${BOT_TOKEN}/sendMessage', data))
except Exception as e:
    print(f'Telegram send failed: {e}')
" 2>/dev/null
}

log "=========================================="
log "🚨 EMERGENCY KILL SWITCH ACTIVATED"
log "Reason: ${REASON}"
log "=========================================="

# ─── Step 1: 加载 API credentials ───
CRED_FILE="${PROJECT}/config/credentials.env"
if [ ! -f "$CRED_FILE" ]; then
  log "ERROR: credentials.env not found at ${CRED_FILE}"
  send_tg "🚨 Kill Switch 失败: credentials.env 未找到，请手动登录币安平仓！"
  exit 1
fi

source "$CRED_FILE"

if [ -z "${BINANCE_API_KEY:-}" ] || [ -z "${BINANCE_API_SECRET:-}" ]; then
  log "ERROR: BINANCE_API_KEY or BINANCE_API_SECRET not set"
  send_tg "🚨 Kill Switch 失败: API key 未配置，请手动平仓！"
  exit 1
fi

# 判断 testnet vs 实盘
if [ "${BINANCE_TESTNET:-true}" = "true" ]; then
  SPOT_BASE="https://testnet.binance.vision"
  FUTURES_BASE="https://testnet.binancefuture.com"
  log "Mode: TESTNET"
else
  SPOT_BASE="https://api.binance.com"
  FUTURES_BASE="https://fapi.binance.com"
  log "Mode: PRODUCTION ⚠️"
fi

# ─── Step 2: 执行平仓 (Python, 更可靠) ───
log "Executing emergency close via Python..."

python3 << 'PYEOF'
import hmac, hashlib, time, json, urllib.request, urllib.parse, os, sys

API_KEY = os.environ.get("BINANCE_API_KEY", "")
API_SECRET = os.environ.get("BINANCE_API_SECRET", "")
TESTNET = os.environ.get("BINANCE_TESTNET", "true") == "true"

SPOT_BASE = "https://testnet.binance.vision" if TESTNET else "https://api.binance.com"
FUTURES_BASE = "https://testnet.binancefuture.com" if TESTNET else "https://fapi.binance.com"

def sign(params: dict) -> str:
    query = urllib.parse.urlencode(params)
    sig = hmac.new(API_SECRET.encode(), query.encode(), hashlib.sha256).hexdigest()
    return query + "&signature=" + sig

def api_request(base: str, path: str, method: str = "GET", params: dict = None):
    if params is None:
        params = {}
    params["timestamp"] = int(time.time() * 1000)
    params["recvWindow"] = 5000
    url = f"{base}{path}?{sign(params)}"
    req = urllib.request.Request(url, method=method)
    req.add_header("X-MBX-APIKEY", API_KEY)
    if method in ("POST", "DELETE"):
        req.data = b""
    try:
        resp = urllib.request.urlopen(req, timeout=10)
        return json.loads(resp.read())
    except urllib.error.HTTPError as e:
        body = e.read().decode() if e.fp else ""
        print(f"  API Error {e.code}: {body}", file=sys.stderr)
        return None
    except Exception as e:
        print(f"  Request failed: {e}", file=sys.stderr)
        return None

results = {"spot_orders_cancelled": 0, "futures_orders_cancelled": 0, "futures_positions_closed": 0, "errors": []}

# --- Cancel all spot open orders ---
print("[1/4] Cancelling spot open orders...")
spot_orders = api_request(SPOT_BASE, "/api/v3/openOrders")
if spot_orders:
    for order in spot_orders:
        symbol = order["symbol"]
        r = api_request(SPOT_BASE, "/api/v3/order", "DELETE", {"symbol": symbol, "orderId": order["orderId"]})
        if r:
            results["spot_orders_cancelled"] += 1
            print(f"  Cancelled spot order: {symbol} #{order['orderId']}")
        else:
            results["errors"].append(f"Failed to cancel spot {symbol} #{order['orderId']}")

# --- Cancel all futures open orders ---
print("[2/4] Cancelling futures open orders...")
futures_orders = api_request(FUTURES_BASE, "/fapi/v1/openOrders")
if futures_orders:
    for order in futures_orders:
        symbol = order["symbol"]
        r = api_request(FUTURES_BASE, "/fapi/v1/allOpenOrders", "DELETE", {"symbol": symbol})
        if r:
            results["futures_orders_cancelled"] += 1
            print(f"  Cancelled futures orders: {symbol}")
        else:
            results["errors"].append(f"Failed to cancel futures {symbol}")

# --- Close all futures positions ---
print("[3/4] Closing all futures positions...")
positions = api_request(FUTURES_BASE, "/fapi/v2/positionRisk")
if positions:
    for pos in positions:
        amt = float(pos.get("positionAmt", 0))
        if amt == 0:
            continue
        symbol = pos["symbol"]
        side = "SELL" if amt > 0 else "BUY"
        qty = abs(amt)
        r = api_request(FUTURES_BASE, "/fapi/v1/order", "POST", {
            "symbol": symbol,
            "side": side,
            "type": "MARKET",
            "quantity": str(qty),
            "reduceOnly": "true"
        })
        if r:
            results["futures_positions_closed"] += 1
            print(f"  Closed position: {symbol} {amt} → {side} {qty}")
        else:
            results["errors"].append(f"Failed to close {symbol} position {amt}")

# --- Summary ---
print("\n[4/4] Summary:")
print(f"  Spot orders cancelled: {results['spot_orders_cancelled']}")
print(f"  Futures orders cancelled: {results['futures_orders_cancelled']}")
print(f"  Futures positions closed: {results['futures_positions_closed']}")
if results["errors"]:
    print(f"  Errors: {len(results['errors'])}")
    for e in results["errors"]:
        print(f"    - {e}")

# Write summary to stdout for bash to capture
print(json.dumps(results))
PYEOF

KILL_STATUS=$?

# ─── Step 3: 停止 trading bot 进程 ───
log "Stopping trading bot processes..."
pkill -f "crypto.*bot\|trading.*bot\|crypto_bot\|trade_bot" 2>/dev/null && log "Bot processes killed" || log "No bot processes found"

# 停止 operator tmux window
tmux send-keys -t "clawteam-crypto-trading:operator" C-c 2>/dev/null || true

# ─── Step 4: 发 Telegram 告警 ───
log "Sending Telegram emergency alert..."
send_tg "🚨🚨🚨 EMERGENCY KILL SWITCH ACTIVATED

⏰ Time: ${TIMESTAMP}
📝 Reason: ${REASON}
🔧 Exit code: ${KILL_STATUS}

Actions taken:
• All open orders cancelled (spot + futures)
• All futures positions closed (market)
• Trading bot processes killed

⚠️ Please verify on Binance that all positions are closed!"

log "Kill switch execution completed (exit: ${KILL_STATUS})"
log "=========================================="

echo ""
echo "🚨 Kill switch executed. Check Telegram for confirmation."
echo "⚠️  VERIFY on Binance that all positions are actually closed!"
