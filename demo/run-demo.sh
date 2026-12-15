#!/usr/bin/env bash
# BlindBid scripted demo against a local gnodev chain.
#
# Prereqs: `gno`, `gnokey`, `gnodev` on PATH (gnolang/gno), python3.
# What it does, end to end, with real transactions on a local chain:
#   1. starts gnodev with the realm pre-deployed, 4 funded demo accounts
#   2. seller creates an auction (reserve 100ugnot, deposit/max bid 1000ugnot)
#   3. three bidders commit sealed bids 800 / 500 / 300 ugnot
#   4. all three reveal
#   5. settle -> winner pays the SECOND price (500), credits booked
#   6. everyone withdraws; final render printed
# Every command and its output is echoed so the log is the evidence.
# Demo keys are throwaway local keys created in a temp home; the password
# is a fixed demo string, not a secret.
set -euo pipefail
cd "$(dirname "$0")/.."

REALM_PATH="gno.land/r/g1gqgykqww9unlvjl4j2tgjjpz4y9jw7h5d3uj8h/blindbid"
RPC="127.0.0.1:26657"
CHAIN_ID="dev"
export GNOROOT="${GNOROOT:-$HOME/workspace/gnome/gno-src}"
DEMO_HOME="$(mktemp -d /tmp/blindbid-demo-home.XXXXXX)"
DEMO_PW="blindbid-demo-password"

echo "== BlindBid demo $(date -u +%FT%TZ) =="
echo "realm: $REALM_PATH (local gnodev chain, chain-id $CHAIN_ID)"

# --- throwaway demo keys ---------------------------------------------------
for k in seller alice bob carol; do
  printf '%s\n%s\n' "$DEMO_PW" "$DEMO_PW" | gnokey add -home "$DEMO_HOME" \
    -insecure-password-stdin "$k" >/dev/null 2>&1
done
addr() { gnokey list -home "$DEMO_HOME" 2>/dev/null | awk -v n="$1" '$0 ~ n {for(i=1;i<=NF;i++) if($i=="addr:") print $(i+1)}'; }
SELLER=$(addr seller); ALICE=$(addr alice); BOB=$(addr bob); CAROL=$(addr carol)
echo "seller=$SELLER"
echo "alice =$ALICE"
echo "bob   =$BOB"
echo "carol =$CAROL"

# --- local chain with realm deployed ---------------------------------------
gnodev local -home "$DEMO_HOME" -no-web -empty-blocks \
  -add-account seller -add-account alice -add-account bob -add-account carol \
  ./realm > /tmp/blindbid-gnodev.log 2>&1 &
GNODEV_PID=$!
trap 'kill $GNODEV_PID 2>/dev/null || true; rm -rf "$DEMO_HOME"' EXIT
for i in $(seq 1 60); do
  curl -s "http://$RPC/status" >/dev/null 2>&1 && break
  sleep 1
done
echo "-- gnodev up (pid $GNODEV_PID), waiting for realm to answer render..."
for i in $(seq 1 60); do
  gnokey query vm/qrender --data "$REALM_PATH:" -remote "$RPC" 2>/dev/null | grep -q "BlindBid" && break
  sleep 1
done
echo "-- realm live at $REALM_PATH"

commitment() { python3 -c "import hashlib,sys; print(hashlib.sha256(f'{sys.argv[1]}:{sys.argv[2]}:{sys.argv[3]}'.encode()).hexdigest())" "$1" "$2" "$3"; }
call() { # key func args...
  local key="$1" fn="$2"; shift 2
  echo "+ gnokey maketx call $key $fn $*"
  local out attempt
  for attempt in 1 2 3; do
    out=$(printf '%s\n' "$DEMO_PW" | gnokey maketx call -home "$DEMO_HOME" \
      -pkgpath "$REALM_PATH" -func "$fn" "$@" \
      -gas-fee 1000000ugnot -gas-wanted 20000000 \
      -broadcast -chainid "$CHAIN_ID" -remote "$RPC" \
      -insecure-password-stdin "$key" 2>&1) || true
    if echo "$out" | grep -q "^OK"; then
      echo "$out" | grep -E "^(OK|GAS|HEIGHT|TX HASH|EVENTS|RETURN)"
      return 0
    fi
    echo "-- attempt $attempt not included yet, retrying in 3s"
    sleep 3
  done
  echo "$out"
  echo "ERROR: $fn by $key was not included after 3 attempts"
  return 1
}
render() { # path
  echo "+ gnokey query vm/qrender --data \"$REALM_PATH:$1\""
  gnokey query vm/qrender --data "$REALM_PATH:$1" -remote "$RPC" 2>&1 | head -40
}

echo
echo "-- seller creates auction (reserve 100, deposit/max bid 1000, 65s commit, 65s reveal)"
call seller CreateAuction -args "Vintage synth" -args "One careful owner, serviced 2026." \
  -args 100 -args 1000 -args 65 -args 65

echo
echo "-- sealed commits: alice 800, bob 500, carol 300 (amounts hidden on-chain)"
call alice CommitBid -args 1 -args "$(commitment "$ALICE" 800 alice-salt)" -send 1000ugnot
call bob   CommitBid -args 1 -args "$(commitment "$BOB" 500 bob-salt)"     -send 1000ugnot
call carol CommitBid -args 1 -args "$(commitment "$CAROL" 300 carol-salt)" -send 1000ugnot

echo
echo "-- render during commit phase (bid amounts must NOT appear)"
render 1

echo
echo "-- waiting for commit window to close (65s)..."
sleep 70

echo
echo "-- reveals: alice 800, bob 500, carol 300"
call alice RevealBid -args 1 -args 800 -args alice-salt
call bob   RevealBid -args 1 -args 500 -args bob-salt
call carol RevealBid -args 1 -args 300 -args carol-salt

echo
echo "-- waiting for reveal window to close (65s)..."
sleep 70

echo
echo "-- settle (anyone may call; carol does)"
call carol Settle -args 1

echo
echo "-- render after settle: winner alice, price 500 (second price, not her 800)"
render 1

echo
echo "-- withdrawals: alice 500 back (1000-500), bob 1000, carol 1000, seller 500"
call alice Withdraw -args 1
call bob Withdraw -args 1
call carol Withdraw -args 1
call seller Withdraw -args 1

echo
echo "== demo done: winner paid the second price, all credits withdrawn =="
