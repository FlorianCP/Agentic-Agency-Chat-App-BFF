#!/bin/bash
# HTTPS for a Hermes gateway and its companion in the home network (macOS, launchd).
#
# Caddy serves two addresses with one self-signed certificate and passes the traffic on:
#   https://<LAN IP>:9443 -> Hermes Webapp  (127.0.0.1:9120)
#   https://<LAN IP>:9444 -> companion      (127.0.0.1:8643)
# No domain and no certificate authority. The app remembers the public key after the user compared
# the code that `code` prints. The script changes nothing in Hermes or in the companion.
#
# Commands: install | status | code | renew | uninstall
# Settings: HTTPS_PROXY_HOME, HTTPS_PROXY_LABEL, HTTPS_PROXY_GATEWAY_PORT, HTTPS_PROXY_COMPANION_PORT,
#   HTTPS_PROXY_GATEWAY, HTTPS_PROXY_COMPANION (host:port of the two services)
set -euo pipefail
umask 077

CADDY_VERSION="2.11.9"
CADDY_SHA512="166a8fdd183dc597ebe3a12d71e2e8eb313ab673ae8d3e286cb92bb0078d04233c23347543f7d7e8285b44136416e6718b0d106afe973de8ede4d81b6809c6bb"
ROOT="${HTTPS_PROXY_HOME:-$HOME/.agency-https}"
LABEL="${HTTPS_PROXY_LABEL:-space.rath.agency-https}"
GATEWAY_PORT="${HTTPS_PROXY_GATEWAY_PORT:-9443}"
COMPANION_PORT="${HTTPS_PROXY_COMPANION_PORT:-9444}"
GATEWAY="${HTTPS_PROXY_GATEWAY:-127.0.0.1:9120}"
COMPANION="${HTTPS_PROXY_COMPANION:-127.0.0.1:8643}"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SERVICE="gui/$(id -u)/$LABEL"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Only real network ports (en*). Containers and virtual machines add bridges that no phone can reach.
addresses() {
  ifconfig | awk '/^[a-z]/ { real = /^en[0-9]/ }
    real && $1 == "inet" && $2 !~ /^(127\.|169\.254\.)/ { print $2 }' | sort -u
}
private_addresses() { addresses | grep -E '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' || true; }

install_caddy() {
  [ "$(uname -m)" = arm64 ] || die "only Apple silicon is supported"
  if [ -x "$ROOT/caddy" ] && [ "$("$ROOT/caddy" version | cut -d' ' -f1)" = "v$CADDY_VERSION" ]; then return; fi
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/caddy.tar.gz" \
    "https://github.com/caddyserver/caddy/releases/download/v$CADDY_VERSION/caddy_${CADDY_VERSION}_mac_arm64.tar.gz"
  if ! printf '%s  %s\n' "$CADDY_SHA512" "$tmp/caddy.tar.gz" | shasum -a 512 -c - >/dev/null; then
    rm -rf "$tmp"; die "the Caddy download has a wrong checksum"
  fi
  tar -xzf "$tmp/caddy.tar.gz" -C "$tmp" caddy
  mv "$tmp/caddy" "$ROOT/caddy"
  rm -rf "$tmp"
}

# The key stays for the life of the installation. The app trusts the key, so a new certificate
# (new address, new end date) needs no new question in the app.
write_certificate() {
  local names="IP:127.0.0.1" address
  for address in $(private_addresses); do names="$names,IP:$address"; done
  [ -s "$ROOT/server.key" ] || openssl ecparam -name prime256v1 -genkey -noout -out "$ROOT/server.key"
  cat > "$ROOT/certificate.cnf" <<CNF
[req]
distinguished_name = name
x509_extensions = server
prompt = no
[name]
CN = Agentic Agency gateway
[server]
subjectAltName = $names
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = serverAuth
CNF
  openssl req -x509 -new -sha256 -days 3650 -key "$ROOT/server.key" -config "$ROOT/certificate.cnf" \
    -out "$ROOT/server.crt.new"
  mv "$ROOT/server.crt.new" "$ROOT/server.crt"
}

# No access log: request addresses can hold one-time tickets.
write_config() {
  cat > "$ROOT/Caddyfile" <<CADDY
{
	admin off
	auto_https off
	persist_config off
	storage file_system "$ROOT/data"
	log {
		level ERROR
		output file "$ROOT/caddy.log" {
			roll_size 5MiB
			roll_keep 2
		}
	}
	servers {
		protocols h1 h2
	}
}
:$GATEWAY_PORT {
	tls "$ROOT/server.crt" "$ROOT/server.key"
	reverse_proxy $GATEWAY
}
:$COMPANION_PORT {
	tls "$ROOT/server.crt" "$ROOT/server.key"
	reverse_proxy $COMPANION
}
CADDY
  "$ROOT/caddy" validate --config "$ROOT/Caddyfile" --adapter caddyfile >/dev/null 2>&1 \
    || die "Caddy does not accept $ROOT/Caddyfile"
}

write_agent() {
  mkdir -p "$(dirname "$PLIST")"
  cat > "$PLIST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$ROOT/caddy</string><string>run</string>
        <string>--config</string><string>$ROOT/Caddyfile</string>
        <string>--adapter</string><string>caddyfile</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/dev/null</string>
    <key>StandardErrorPath</key><string>$ROOT/start.log</string>
</dict>
</plist>
XML
}

loaded() { launchctl print "$SERVICE" >/dev/null 2>&1; }

stop_agent() {
  loaded || return 0
  launchctl bootout "$SERVICE" 2>/dev/null || true
  for _ in $(seq 1 50); do loaded || return 0; sleep 0.2; done
  die "$LABEL does not stop"
}

start_agent() {
  stop_agent
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
}

answers() {  # port, path
  curl -s -o /dev/null -m 5 --cacert "$ROOT/server.crt" -w '%{http_code}' "https://127.0.0.1:$1$2" || true
}

wait_until_up() {
  for _ in $(seq 1 25); do
    [ "$(answers "$GATEWAY_PORT" /api/status)" = 200 ] && [ "$(answers "$COMPANION_PORT" /health)" = 200 ] && return 0
    sleep 0.4
  done
  return 1
}

code() {
  [ -s "$ROOT/server.crt" ] || die "not installed"
  openssl x509 -in "$ROOT/server.crt" -pubkey -noout | openssl ec -pubin -outform DER 2>/dev/null \
    | tail -c 65 | shasum -a 256 | cut -c1-64 | tr 'a-f' 'A-F' | fold -w 16 | sed -E 's/(.{4})(.{4})(.{4})/\1 \2 \3 /'
}

status() {
  if loaded; then echo "service:   running ($LABEL)"; else echo "service:   not loaded"; fi
  echo "gateway:   HTTP $(answers "$GATEWAY_PORT" /api/status)"
  echo "companion: HTTP $(answers "$COMPANION_PORT" /health)"
  local address
  for address in $(private_addresses); do
    echo "addresses: https://$address:$GATEWAY_PORT (Hermes), https://$address:$COMPANION_PORT (companion)"
  done
  if [ -s "$ROOT/server.crt" ]; then
    echo "valid to:  $(openssl x509 -in "$ROOT/server.crt" -noout -enddate | cut -d= -f2)"
    echo "code to compare in the app:"; code
  fi
}

check_port() {
  local holder; holder="$(lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | head -1 || true)"
  [ -z "$holder" ] || die "port $1 is in use by process $holder"
}

case "${1:-}" in
  install)
    loaded || { check_port "$GATEWAY_PORT"; check_port "$COMPANION_PORT"; }
    mkdir -p "$ROOT"
    install_caddy; write_certificate; write_config; write_agent; start_agent
    wait_until_up || { status; die "the services do not answer through Caddy, see $ROOT/caddy.log"; }
    status ;;
  renew)  # New addresses or a new end date. Keeps the key and so the code.
    [ -s "$ROOT/server.key" ] || die "not installed"
    write_certificate; start_agent
    wait_until_up || { status; die "the services do not answer through Caddy, see $ROOT/caddy.log"; }
    status ;;
  status) status ;;
  code) code ;;
  uninstall)  # Keeps the key, so a later install shows the same code.
    stop_agent
    rm -f "$PLIST"
    rm -rf "$ROOT/data" "$ROOT/caddy" "$ROOT/Caddyfile" "$ROOT/caddy.log" "$ROOT/start.log"
    echo "removed; the key and the certificate stay in $ROOT" ;;
  *) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
