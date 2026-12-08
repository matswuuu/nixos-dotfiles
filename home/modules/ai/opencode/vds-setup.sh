#!/usr/bin/env bash
# Prepares a VDS to expose the OpenCode reverse SSH tunnel over HTTPS:
#   * creates a shell-less tunnel user whose key may only open
#     a reverse forward on 127.0.0.1:<port>
#   * makes sure sshd allows TCP forwarding for that user
#   * installs Caddy and adds a site <domain> -> 127.0.0.1:<port>
#   * opens 80/443 in ufw/firewalld if one of them is active
#
# Idempotent: safe to re-run (e.g. to rotate the key or change the domain).
# Runs on the VDS as root. Usually invoked from the PC through the
# `opencode-vds-setup` wrapper, or manually after copying it over:
#   scp vds-setup.sh root@vds: && ssh root@vds bash vds-setup.sh \
#     --domain oc.example.com --pubkey "'$(cat ~/.ssh/opencode-tunnel.pub)'"
set -euo pipefail

# If piped (`bash -s`), anything reading stdin would eat the script itself.
# Package managers below get </dev/null explicitly for that reason.

usage() {
  cat <<EOF
Usage: vds-setup.sh --domain DOMAIN --pubkey 'ssh-ed25519 AAAA...' [options]

  --domain DOMAIN        Public domain served by Caddy (DNS A/AAAA must point here)
  --pubkey KEY           Public key of ~/.ssh/opencode-tunnel on the PC
  --port PORT            VDS loopback port the tunnel binds (default: 4096)
  --user USER            Tunnel user name (default: tunnel)
  --shell-port PORT      Also allow the tunnel to bind 127.0.0.1:PORT (PC sshd)
  --basic-auth USER:PASS Extra Caddy basic auth in front of OpenCode (optional)
  --email EMAIL          ACME account e-mail for Let's Encrypt (optional)
EOF
}

DOMAIN="" PUBKEY="" PORT=4096 TUSER=tunnel BASIC_AUTH="" EMAIL="" SHELL_PORT=""
while (($#)); do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --pubkey) PUBKEY="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --user) TUSER="$2"; shift 2 ;;
    --shell-port) SHELL_PORT="$2"; shift 2 ;;
    --basic-auth) BASIC_AUTH="$2"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -n "$DOMAIN" && -n "$PUBKEY" ]] || { usage >&2; exit 1; }
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "invalid --port: $PORT" >&2; exit 1; }
[[ -z "$SHELL_PORT" || "$SHELL_PORT" =~ ^[0-9]+$ ]] || { echo "invalid --shell-port: $SHELL_PORT" >&2; exit 1; }
[[ "$SHELL_PORT" != "$PORT" ]] || { echo "--shell-port must differ from --port" >&2; exit 1; }

# Listeners the tunnel key may open on the VDS (loopback only).
LISTEN_OPTS="permitlisten=\"127.0.0.1:$PORT\""
LISTEN_SSHD="127.0.0.1:$PORT"
if [[ -n "$SHELL_PORT" ]]; then
  LISTEN_OPTS+=",permitlisten=\"127.0.0.1:$SHELL_PORT\""
  LISTEN_SSHD+=" 127.0.0.1:$SHELL_PORT"
fi
[[ "$PUBKEY" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+)\ [A-Za-z0-9+/=]+ ]] ||
  { echo "--pubkey doesn't look like an OpenSSH public key" >&2; exit 1; }
[[ "$TUSER" =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "invalid --user: $TUSER" >&2; exit 1; }
[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }

log() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# --- tunnel user ---------------------------------------------------------
log "Tunnel user '$TUSER'"
NOLOGIN="$(command -v nologin || echo /usr/sbin/nologin)"
if ! id "$TUSER" >/dev/null 2>&1; then
  useradd --create-home --shell "$NOLOGIN" "$TUSER"
fi
# Lock the password so key auth is the only way in.
passwd -l "$TUSER" >/dev/null 2>&1 || true

THOME="$(getent passwd "$TUSER" | cut -d: -f6)"
install -d -m 700 -o "$TUSER" -g "$(id -gn "$TUSER")" "$THOME/.ssh"
# restrict = no pty/agent/X11/forwarding; then re-allow only the one listener.
printf 'restrict,port-forwarding,%s,command="/bin/false" %s\n' \
  "$LISTEN_OPTS" "$PUBKEY" >"$THOME/.ssh/authorized_keys"
chown "$TUSER:$(id -gn "$TUSER")" "$THOME/.ssh/authorized_keys"
chmod 600 "$THOME/.ssh/authorized_keys"

# --- sshd ----------------------------------------------------------------
log "sshd: allow remote forwarding for '$TUSER'"
SSHD_DROPIN=/etc/ssh/sshd_config.d/50-opencode-tunnel.conf
if grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config 2>/dev/null; then
  install -d /etc/ssh/sshd_config.d
  cat >"$SSHD_DROPIN" <<EOF
# Managed by opencode vds-setup.sh
Match User $TUSER
    AllowTcpForwarding remote
    PermitListen $LISTEN_SSHD
    GatewayPorts no
    X11Forwarding no
    AllowAgentForwarding no
    PermitTTY no
    ClientAliveInterval 15
    ClientAliveCountMax 3
EOF
else
  echo "   /etc/ssh/sshd_config has no sshd_config.d Include; skipping drop-in." >&2
  echo "   Make sure AllowTcpForwarding is not 'no' for user $TUSER." >&2
fi
sshd -t
if [[ "$(sshd -T -C "user=$TUSER,host=localhost,addr=127.0.0.1" 2>/dev/null |
  awk '/^allowtcpforwarding/{print $2}')" == "no" ]]; then
  echo "!! sshd still has AllowTcpForwarding no for $TUSER (overridden earlier in config?)" >&2
fi
# (socket-activated sshd, e.g. newer Ubuntu, reads config per connection)
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null ||
  rc-service sshd reload 2>/dev/null || true

# --- Caddy ---------------------------------------------------------------
if ! have caddy; then
  log "Installing Caddy"
  if have apt-get; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq </dev/null
    apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https curl gnupg </dev/null
    curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key |
      gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt \
      >/etc/apt/sources.list.d/caddy-stable.list
    chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -qq </dev/null
    apt-get install -y -qq caddy </dev/null
  elif have dnf; then
    dnf install -y 'dnf-command(copr)' </dev/null
    dnf copr enable -y @caddy/caddy </dev/null
    dnf install -y caddy </dev/null
  elif have pacman; then
    pacman -Sy --noconfirm --needed caddy </dev/null
  elif have apk; then
    apk add --no-cache caddy caddy-openrc </dev/null
  else
    echo "Unsupported distro: install caddy manually and re-run." >&2
    exit 1
  fi
fi

log "Caddy site $DOMAIN -> 127.0.0.1:$PORT"
install -d /etc/caddy/sites
CADDYFILE=/etc/caddy/Caddyfile
IMPORT_LINE='import /etc/caddy/sites/*.caddy'

# Replace the stock package Caddyfile (a :80 file_server demo); otherwise
# keep the existing config and just add the import line.
if [[ ! -f "$CADDYFILE" ]] || grep -q 'The Caddyfile is an easy way to configure' "$CADDYFILE"; then
  if [[ -f "$CADDYFILE" && ! -f "$CADDYFILE.orig" ]]; then cp "$CADDYFILE" "$CADDYFILE.orig"; fi
  {
    if [[ -n "$EMAIL" ]]; then printf '{\n\temail %s\n}\n\n' "$EMAIL"; fi
    echo "$IMPORT_LINE"
  } >"$CADDYFILE"
elif ! grep -qF "$IMPORT_LINE" "$CADDYFILE"; then
  printf '\n%s\n' "$IMPORT_LINE" >>"$CADDYFILE"
fi

AUTH_BLOCK=""
if [[ -n "$BASIC_AUTH" ]]; then
  BA_USER="${BASIC_AUTH%%:*}" BA_PASS="${BASIC_AUTH#*:}"
  [[ "$BA_USER" != "$BASIC_AUTH" && -n "$BA_PASS" ]] || { echo "--basic-auth must be USER:PASS" >&2; exit 1; }
  BA_HASH="$(caddy hash-password --plaintext "$BA_PASS")"
  AUTH_BLOCK="$(printf '\tbasic_auth {\n\t\t%s %s\n\t}\n' "$BA_USER" "$BA_HASH")"
fi

cat >/etc/caddy/sites/opencode.caddy <<EOF
# Managed by opencode vds-setup.sh
$DOMAIN {
	encode zstd gzip
${AUTH_BLOCK}
	reverse_proxy 127.0.0.1:$PORT {
		# SSE / streaming responses
		flush_interval -1
	}
	header {
		Strict-Transport-Security "max-age=31536000"
		X-Content-Type-Options nosniff
		Referrer-Policy no-referrer
		-Server
	}
}
EOF

caddy fmt --overwrite /etc/caddy/sites/opencode.caddy >/dev/null 2>&1 || true
if ! VALIDATE_OUT="$(caddy validate --adapter caddyfile --config "$CADDYFILE" 2>&1)"; then
  echo "$VALIDATE_OUT" >&2
  exit 1
fi

if have systemctl; then
  systemctl enable caddy >/dev/null 2>&1 || true
  systemctl reload caddy 2>/dev/null || systemctl restart caddy
elif have rc-service; then
  rc-update add caddy default >/dev/null 2>&1 || true
  rc-service caddy restart
fi

# --- firewall ------------------------------------------------------------
if have ufw && ufw status 2>/dev/null | grep -q 'Status: active'; then
  log "ufw: allowing 80,443/tcp"
  ufw allow 80/tcp >/dev/null
  ufw allow 443/tcp >/dev/null
elif have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
  log "firewalld: allowing http/https"
  firewall-cmd -q --permanent --add-service=http --add-service=https
  firewall-cmd -q --reload
fi

log "Done."
cat <<EOF
   Point DNS for $DOMAIN at this server if you haven't yet; Caddy will
   obtain the certificate on the first request.
   Once the PC tunnel is up, check here with:
     ss -ltn 'sport = :$PORT'
     curl -sI http://127.0.0.1:$PORT
EOF
if [[ -n "$SHELL_PORT" ]]; then
  cat <<EOF
   PC shell (loopback only, not public): from any machine with an account here
     ssh -J <you>@$DOMAIN -p $SHELL_PORT <pc-user>@127.0.0.1
EOF
fi
