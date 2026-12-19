#!/usr/bin/env bash
# Prepares a VDS for a reverse SSH tunnel carrying one or more forwards:
#   * creates a shell-less tunnel user whose key may only open reverse
#     forwards on 127.0.0.1:<port> for the listed ports
#   * makes sure sshd allows TCP forwarding for that user
#   * for forwards with a domain: installs Caddy and adds a site
#     <domain> -> 127.0.0.1:<port>, and opens 80/443 in ufw/firewalld
#   * for --public forwards: lets the tunnel bind 0.0.0.0:<port> instead
#     (plain TCP, no Caddy) and opens <port>/tcp in ufw/firewalld
#   * removes Caddy sites of this tunnel user that are no longer listed
#
# Idempotent: safe to re-run (to rotate the key, add/remove forwards, ...).
# Runs on the VDS as root. Usually invoked from the PC through the
# `reverse-tunnel-setup` wrapper (home/modules/reverse-tunnel), or manually:
#   scp vds-setup.sh root@vds: && ssh root@vds bash vds-setup.sh \
#     --pubkey "'$(cat ~/.ssh/reverse-tunnel.pub)'" \
#     --forward opencode:4096:oc.example.com --forward ssh:2222
set -euo pipefail

# If piped (`bash -s`), anything reading stdin would eat the script itself.
# Package managers below get </dev/null explicitly for that reason.

usage() {
  cat <<EOF
Usage: vds-setup.sh --pubkey 'ssh-ed25519 AAAA...' --forward NAME:PORT[:DOMAIN]... [options]

  --pubkey KEY                Public key of the tunnel key on the PC
  --forward NAME:PORT[:DOMAIN]
                              Allow the tunnel to bind 127.0.0.1:PORT on the VDS.
                              With DOMAIN, Caddy serves it over HTTPS (DNS must
                              point here); without, it stays loopback-only.
                              Repeatable.
  --user USER                 Tunnel user name (default: tunnel)
  --basic-auth NAME:USER:PASS Caddy basic auth in front of forward NAME (repeatable)
  --public NAME               Bind forward NAME on 0.0.0.0 (raw public TCP port,
                              no domain/Caddy) and open it in the firewall (repeatable)
  --email EMAIL               ACME account e-mail for Let's Encrypt (optional)
EOF
}

PUBKEY="" TUSER=tunnel EMAIL=""
FORWARDS=()
declare -A BASIC_AUTH=() PUBLIC=()
while (($#)); do
  case "$1" in
    --pubkey) PUBKEY="$2"; shift 2 ;;
    --forward) FORWARDS+=("$2"); shift 2 ;;
    --user) TUSER="$2"; shift 2 ;;
    --basic-auth) BASIC_AUTH["${2%%:*}"]="${2#*:}"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    --public) PUBLIC["$2"]=1; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -n "$PUBKEY" && ${#FORWARDS[@]} -gt 0 ]] || { usage >&2; exit 1; }
[[ "$PUBKEY" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+)\ [A-Za-z0-9+/=]+ ]] ||
  { echo "--pubkey doesn't look like an OpenSSH public key" >&2; exit 1; }
[[ "$TUSER" =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "invalid --user: $TUSER" >&2; exit 1; }

# Parse forwards into NAMES / PORT_OF / DOMAIN_OF.
NAMES=()
declare -A PORT_OF=() DOMAIN_OF=() SEEN_PORT=()
for spec in "${FORWARDS[@]}"; do
  IFS=: read -r name port domain <<<"$spec"
  [[ "$name" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || { echo "invalid forward name in '$spec'" >&2; exit 1; }
  if ! [[ "$port" =~ ^[0-9]+$ ]] || ((port < 1 || port > 65535)); then
    echo "invalid port in '$spec'" >&2; exit 1
  fi
  [[ -z "${PORT_OF[$name]:-}" ]] || { echo "duplicate forward name: $name" >&2; exit 1; }
  [[ -z "${SEEN_PORT[$port]:-}" ]] || { echo "duplicate forward port: $port" >&2; exit 1; }
  NAMES+=("$name")
  PORT_OF[$name]="$port"
  DOMAIN_OF[$name]="${domain:-}"
  SEEN_PORT[$port]=1
done
for name in "${!BASIC_AUTH[@]}"; do
  [[ -n "${DOMAIN_OF[$name]:-}" ]] || { echo "--basic-auth for '$name', which has no domain" >&2; exit 1; }
done
for name in "${!PUBLIC[@]}"; do
  [[ -n "${PORT_OF[$name]:-}" ]] || { echo "--public for unknown forward '$name'" >&2; exit 1; }
  [[ -z "${DOMAIN_OF[$name]}" ]] || { echo "--public forward '$name' can't have a domain" >&2; exit 1; }
done
[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }

log() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Listeners the tunnel key may open on the VDS (loopback only).
# Public forwards bind 0.0.0.0, which needs GatewayPorts clientspecified;
# permitlisten still pins every port to its exact bind address.
LISTEN_OPTS="" LISTEN_SSHD=""
HAS_DOMAIN="" GATEWAY_PORTS=no
for name in "${NAMES[@]}"; do
  bind=127.0.0.1
  if [[ -n "${PUBLIC[$name]:-}" ]]; then bind=0.0.0.0 GATEWAY_PORTS=clientspecified; fi
  LISTEN_OPTS+="permitlisten=\"$bind:${PORT_OF[$name]}\","
  LISTEN_SSHD+=" $bind:${PORT_OF[$name]}"
  [[ -z "${DOMAIN_OF[$name]}" ]] || HAS_DOMAIN=1
done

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
# restrict = no pty/agent/X11/forwarding; then re-allow only the listeners.
printf 'restrict,port-forwarding,%scommand="/bin/false" %s\n' \
  "$LISTEN_OPTS" "$PUBKEY" >"$THOME/.ssh/authorized_keys"
chown "$TUSER:$(id -gn "$TUSER")" "$THOME/.ssh/authorized_keys"
chmod 600 "$THOME/.ssh/authorized_keys"

# --- sshd ----------------------------------------------------------------
log "sshd: allow remote forwarding for '$TUSER' on${LISTEN_SSHD}"
SSHD_DROPIN="/etc/ssh/sshd_config.d/50-reverse-tunnel-$TUSER.conf"
# Pre-generalisation drop-in (opencode-only setup).
if grep -qs 'Managed by opencode vds-setup.sh' /etc/ssh/sshd_config.d/50-opencode-tunnel.conf; then
  rm -f /etc/ssh/sshd_config.d/50-opencode-tunnel.conf
fi
if grep -qE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config 2>/dev/null; then
  install -d /etc/ssh/sshd_config.d
  cat >"$SSHD_DROPIN" <<EOF
# Managed by reverse-tunnel vds-setup.sh
Match User $TUSER
    AllowTcpForwarding remote
    PermitListen${LISTEN_SSHD}
    GatewayPorts $GATEWAY_PORTS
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
SITES_DIR=/etc/caddy/sites
SITE_PREFIX="rt-$TUSER-"
CADDY_CHANGED=""

# Drop sites of this tunnel user that are no longer listed, plus the
# pre-generalisation opencode site.
if [[ -d "$SITES_DIR" ]]; then
  for f in "$SITES_DIR/$SITE_PREFIX"*.caddy "$SITES_DIR/opencode.caddy"; do
    [[ -f "$f" ]] || continue
    grep -qE 'Managed by (reverse-tunnel|opencode) vds-setup.sh' "$f" || continue
    name="$(basename "$f" .caddy)"
    name="${name#"$SITE_PREFIX"}"
    if [[ "$f" == "$SITES_DIR/opencode.caddy" || -z "${DOMAIN_OF[$name]:-}" ]]; then
      log "Caddy: removing stale site $(basename "$f")"
      rm -f "$f"
      CADDY_CHANGED=1
    fi
  done
fi

if [[ -n "$HAS_DOMAIN" ]] && ! have caddy; then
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

if [[ -n "$HAS_DOMAIN" ]]; then
  install -d "$SITES_DIR"
  CADDYFILE=/etc/caddy/Caddyfile
  IMPORT_LINE="import $SITES_DIR/*.caddy"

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

  for name in "${NAMES[@]}"; do
    domain="${DOMAIN_OF[$name]}" port="${PORT_OF[$name]}"
    [[ -n "$domain" ]] || continue
    log "Caddy site $domain -> 127.0.0.1:$port ($name)"

    AUTH_BLOCK=""
    if [[ -n "${BASIC_AUTH[$name]:-}" ]]; then
      ba="${BASIC_AUTH[$name]}"
      BA_USER="${ba%%:*}" BA_PASS="${ba#*:}"
      [[ "$BA_USER" != "$ba" && -n "$BA_USER" && -n "$BA_PASS" ]] ||
        { echo "--basic-auth must be NAME:USER:PASS" >&2; exit 1; }
      BA_HASH="$(caddy hash-password --plaintext "$BA_PASS")"
      AUTH_BLOCK="$(printf '\tbasic_auth {\n\t\t%s %s\n\t}\n' "$BA_USER" "$BA_HASH")"
    fi

    site="$SITES_DIR/$SITE_PREFIX$name.caddy"
    cat >"$site" <<EOF
# Managed by reverse-tunnel vds-setup.sh (user $TUSER, forward $name)
$domain {
	encode zstd gzip
${AUTH_BLOCK}
	reverse_proxy 127.0.0.1:$port {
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
    caddy fmt --overwrite "$site" >/dev/null 2>&1 || true
  done
  CADDY_CHANGED=1
fi

if [[ -n "$CADDY_CHANGED" ]] && have caddy; then
  if ! VALIDATE_OUT="$(caddy validate --adapter caddyfile --config /etc/caddy/Caddyfile 2>&1)"; then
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
fi

# --- firewall ------------------------------------------------------------
# (Ports of forwards that stop being public are not closed automatically.)
for name in "${!PUBLIC[@]}"; do
  port="${PORT_OF[$name]}"
  if have ufw && ufw status 2>/dev/null | grep -q 'Status: active'; then
    log "ufw: allowing $port/tcp ($name)"
    ufw allow "$port/tcp" >/dev/null
  elif have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
    log "firewalld: allowing $port/tcp ($name)"
    firewall-cmd -q --permanent --add-port="$port/tcp"
    firewall-cmd -q --reload
  fi
done
if [[ -n "$HAS_DOMAIN" ]]; then
  if have ufw && ufw status 2>/dev/null | grep -q 'Status: active'; then
    log "ufw: allowing 80,443/tcp"
    ufw allow 80/tcp >/dev/null
    ufw allow 443/tcp >/dev/null
  elif have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then
    log "firewalld: allowing http/https"
    firewall-cmd -q --permanent --add-service=http --add-service=https
    firewall-cmd -q --reload
  fi
fi

log "Done."
echo "   Once the PC tunnel is up, check here with:"
for name in "${NAMES[@]}"; do
  port="${PORT_OF[$name]}" domain="${DOMAIN_OF[$name]}"
  if [[ -n "${PUBLIC[$name]:-}" ]]; then
    echo "     $name: ss -ltn 'sport = :$port'   (public TCP: 0.0.0.0:$port)"
  elif [[ -n "$domain" ]]; then
    echo "     $name: ss -ltn 'sport = :$port'   (public: https://$domain, DNS must point here)"
  else
    echo "     $name: ss -ltn 'sport = :$port'   (loopback only; ssh -L / -J through this VDS)"
  fi
done
