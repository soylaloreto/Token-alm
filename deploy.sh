#!/usr/bin/env bash
# deploy.sh - Script de deploy completo para Token ALMA
set -euo pipefail

CONTRACT_WASM=${1:-target/wasm32-none/release/token_alm.wasm}
NETWORK=${NETWORK:-testnet}
SOURCE=${SOURCE:-alice}
HORIZON=${HORIZON:-https://horizon-testnet.stellar.org}
TIMEOUT_SECS=${TIMEOUT_SECS:-30}

log() { printf '%s\n' "$*"; }
err() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
require_cmd() { command -v "$1" >/dev/null 2>&1 || err "required command not found: $1"; }

require_cmd stellar
require_cmd jq
require_cmd curl

[ -f "$CONTRACT_WASM" ] || err "WASM not found: $CONTRACT_WASM"

log "🚀 Iniciando deploy de Token ALMA..."
log ""
log "📦 Building contract..."
stellar contract build

log ""
log "🌐 Deploying to $NETWORK..."
DEPLOY_OUT=$(stellar contract deploy \
  --wasm "$CONTRACT_WASM" \
  --source "$SOURCE" \
  --network "$NETWORK" 2>&1) || {
    printf 'Deploy failed:\n%s\n' "$DEPLOY_OUT"
    exit 1
}

# Parse CONTRACT_ID (JSON or plain text)
CONTRACT_ID=""
if printf '%s\n' "$DEPLOY_OUT" | jq -e . >/dev/null 2>&1; then
  CONTRACT_ID=$(printf '%s\n' "$DEPLOY_OUT" | jq -r '.id // .contract_id // .wasm_id // empty')
else
  CONTRACT_ID=$(printf '%s\n' "$DEPLOY_OUT" | grep -Eo 'C[A-Z2-7]{55}' | head -n1 || true)
fi

[ -n "$CONTRACT_ID" ] || { printf 'Could not determine contract id. Raw output:\n%s\n' "$DEPLOY_OUT"; exit 1; }
log "✅ Contract deployed at: $CONTRACT_ID"

# Save contract id
mkdir -p .soroban
printf '%s\n' "$CONTRACT_ID" > .soroban/token_id
export TOKEN_CONTRACT_ID=$CONTRACT_ID

# Helper: run invoke and wait for tx (captures output)
invoke_and_wait() {
  local out tx_hash resp
  out=$(stellar contract invoke "$@" 2>&1) || { printf 'Invoke failed:\n%s\n' "$out"; return 1; }
  tx_hash=$(printf '%s\n' "$out" | grep -Eo '[0-9a-f]{64}' | head -n1 || true)
  if [ -n "$tx_hash" ]; then
    printf 'Waiting up to %s seconds for tx %s to index...\n' "$TIMEOUT_SECS" "$tx_hash"
    end=$((SECONDS + TIMEOUT_SECS))
    while [ $SECONDS -lt $end ]; do
      resp=$(curl -s "$HORIZON/transactions/$tx_hash")
      if printf '%s\n' "$resp" | jq -e '.ledger? // .successful? // empty' >/dev/null 2>&1; then
        printf '%s\n' "$resp" | jq '.'
        break
      fi
      sleep 1
    done
  else
    printf '%s\n' "$out"
  fi
  return 0
}

# Initialize
log ""
log "🎯 Initializing token..."
ADMIN_ADDR=$(stellar keys address "$SOURCE")
invoke_and_wait --id "$CONTRACT_ID" --source-account "$SOURCE" --network "$NETWORK" -- initialize --admin "$ADMIN_ADDR" --name "Token Alma" --symbol "ALM" --decimals 7

# Mint initial supply (10,000,000 tokens with 7 decimals -> 100000000000000 stroops)
log ""
log "💰 Minting initial supply..."
TO_ADDR="$ADMIN_ADDR"
AMOUNT=100000000000000
invoke_and_wait --id "$CONTRACT_ID" --source-account "$SOURCE" --network "$NETWORK" -- mint --to "$TO_ADDR" --amount "$AMOUNT"

# --- Verificación sin depender de --output ---
parse_json_value() {
  local raw="$1"
  # trim leading/trailing whitespace
  raw=$(printf '%s' "$raw" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
  if printf '%s' "$raw" | grep -q -e '^{\|^\['; then
    printf '%s' "$raw" | jq -r '.value // .result // ._embedded.records[0].result // .[]? // empty' 2>/dev/null || true
  else
    # If multiple lines, take first non-empty
    printf '%s' "$raw" | sed -n '1,3p' | tr -d '\r\n'
  fi
}

log ""
log "🔍 Verifying deployment..."
NAME_RAW=$(stellar contract invoke --id "$CONTRACT_ID" --source-account "$SOURCE" --network "$NETWORK" -- name 2>&1 || true)
SYMBOL_RAW=$(stellar contract invoke --id "$CONTRACT_ID" --source-account "$SOURCE" --network "$NETWORK" -- symbol 2>&1 || true)
SUPPLY_RAW=$(stellar contract invoke --id "$CONTRACT_ID" --source-account "$SOURCE" --network "$NETWORK" -- total_supply 2>&1 || true)

NAME=$(parse_json_value "$NAME_RAW")
SYMBOL=$(parse_json_value "$SYMBOL_RAW")
SUPPLY=$(parse_json_value "$SUPPLY_RAW")

NAME=${NAME:-<unknown>}
SYMBOL=${SYMBOL:-<unknown>}
SUPPLY=${SUPPLY:-<unknown>}

log ""
log "✅ Token Details:"
log "  Name: $NAME"
log "  Symbol: $SYMBOL"
log "  Total Supply: $SUPPLY stroops"
log "  Contract ID: $CONTRACT_ID"

log ""
log "🎉 Deployment complete!"
log ""
log "🔗 View in explorer:"
log "https://stellar.expert/explorer/testnet/contract/$CONTRACT_ID"