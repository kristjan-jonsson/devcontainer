#!/usr/bin/env bash
# Default-deny outbound firewall for the Claude sandbox (nftables).
# Allows: loopback, established, DNS to the container's resolvers,
#         GitHub ranges (from api.github.com/meta), and hosts in allowed-domains.txt.
set -euo pipefail

DOMAINS_FILE=/etc/claude-firewall/allowed-domains.txt
REFRESH_SECONDS=10
TABLE=claude_fw

# If anything fails during setup, leave the box locked down (drop all outbound).
lockdown() {
  echo "init-firewall: setup failed — locking down outbound traffic" >&2
  nft -f - <<NFT || true
table inet $TABLE
delete table inet $TABLE
table inet $TABLE {
  chain output { type filter hook output priority 0; policy drop; oif "lo" accept; }
}
NFT
  exit 1
}
trap lockdown ERR

read_domains() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$DOMAINS_FILE" | grep -v '^$' || true; }
resolvers() { awk '/^nameserver/ {print $2}' /etc/resolv.conf; }

resolve_into_set() {
  local d ip
  for d in $(read_domains); do
    for ip in $(dig +short +time=2 +tries=1 A "$d" | grep -E '^[0-9.]+$' || true); do
      nft add element inet $TABLE allowed4 "{ $ip timeout 10m }" 2>/dev/null || true
    done
  done
}

if [[ "${1:-}" == "--refresh" ]]; then
  trap - ERR
  while sleep "$REFRESH_SECONDS"; do resolve_into_set; done
fi

# --- Build ruleset (atomically) while traffic is still open so we can fetch GitHub meta.
GH_META=$(curl -fsS --max-time 15 https://api.github.com/meta)
GH4=$(echo "$GH_META" | jq -r '(.web + .api + .git) | .[]' | grep -v ':' | sort -u | paste -sd, -)
GH6=$(echo "$GH_META" | jq -r '(.web + .api + .git) | .[]' | grep ':'  | sort -u | paste -sd, -)

DNS4=$(resolvers | grep -v ':' | paste -sd, - || true)

nft -f - <<NFT
table inet $TABLE
delete table inet $TABLE
table inet $TABLE {
  set github4 { type ipv4_addr; flags interval; auto-merge; ${GH4:+elements = { $GH4 }} }
  set github6 { type ipv6_addr; flags interval; auto-merge; ${GH6:+elements = { $GH6 }} }
  set allowed4 { type ipv4_addr; flags timeout; }
  set dns4 { type ipv4_addr; ${DNS4:+elements = { $DNS4 }} }

  chain input {
    type filter hook input priority 0; policy drop;
    iif "lo" accept
    ct state established,related accept
  }

  chain output {
    type filter hook output priority 0; policy drop;
    oif "lo" accept
    ct state established,related accept
    ip daddr @dns4 udp dport 53 accept
    ip daddr @dns4 tcp dport 53 accept
    ip daddr @github4 tcp dport { 22, 80, 443 } accept
    ip6 daddr @github6 tcp dport { 22, 80, 443 } accept
    ip daddr @allowed4 tcp dport { 80, 443 } accept
    # Fail fast instead of hanging on blocked hosts.
    meta l4proto tcp reject with tcp reset
    reject
  }
}
NFT

resolve_into_set
trap - ERR

# --- Background refresher: CDN IPs rotate, so re-resolve periodically.
pkill -f 'init-firewall.sh --refresh' 2>/dev/null || true
nohup "$0" --refresh >/dev/null 2>&1 &

# --- Verify.
if curl -fsS --max-time 5 https://example.com >/dev/null 2>&1; then
  echo "init-firewall: FAIL — example.com is reachable" >&2; lockdown
fi
curl -fsS --max-time 10 https://api.github.com/zen >/dev/null || { echo "init-firewall: FAIL — GitHub unreachable" >&2; lockdown; }
curl -sS  --max-time 10 -o /dev/null https://api.anthropic.com || { echo "init-firewall: FAIL — Anthropic unreachable" >&2; lockdown; }
echo "init-firewall: OK (example.com blocked; GitHub + Anthropic reachable)"
