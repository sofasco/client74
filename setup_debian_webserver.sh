#!/usr/bin/env bash
# setup_debian_webserver.sh
# Automates: IP/DNS config, nginx install, HTTPS (Let's Encrypt or self-signed)
# Designed for Debian (VMs like VirtualBox / Oracle VM). Interactive with non-interactive flags.
# Creator: FERZPEDIA

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
BACKUP_DIR="/root/ferzpedia_backup_$TIMESTAMP"
mkdir -p "$BACKUP_DIR"

usage(){
  cat <<EOF
Usage: $0 [options]
Options:
  -i IP            static IP to set (e.g. 192.0.2.10)
  -m NETMASK       netmask (e.g. 24 or 255.255.255.0)
  -g GATEWAY       gateway IP
  -n DNS           DNS servers (comma separated) e.g. 1.1.1.1,8.8.8.8
  -D DOMAIN        domain name to configure (optional; needed for letsencrypt)
  --persist        try to make IP config persistent (writes /etc/network/interfaces.d/)
  --https [auto|letsencrypt|selfsigned]
  -e EMAIL         email for Let's Encrypt registration
  -y               non-interactive (assume yes)
  -h               show this help

Examples:
  sudo $0 -i 192.168.56.101 -m 24 -g 192.168.56.1 -n 1.1.1.1 -D example.com --persist --https=auto -e admin@example.com -y

Notes:
  - Running this script modifies network and system services. Use in VM snapshot or test first.
  - For NAT VMs you may need port forwarding for 80/443 to the VM.
  - If Let's Encrypt is selected, domain must resolve to this VM's public IP and ports 80/443 open.
Creator: FERZPEDIA
EOF
}

CONFIRM=0
PERSIST=0
HTTPS_MODE="auto"
EMAIL=""
IP=""
NETMASK=""
GATEWAY=""
DNS=""
DOMAIN=""
PRE_FLIGHT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i) IP=$2; shift 2;;
    -m) NETMASK=$2; shift 2;;
    -g) GATEWAY=$2; shift 2;;
    -n) DNS=$2; shift 2;;
    -D) DOMAIN=$2; shift 2;;
    --persist) PERSIST=1; shift;;
    --https) HTTPS_MODE=$2; shift 2;;
    -e) EMAIL=$2; shift 2;;
    -y) CONFIRM=1; shift;;
    -h) usage; exit 0;;
    --preflight) PRE_FLIGHT=1; shift;;
    --) shift; break;;
    *) echo "Unknown option: $1"; usage; exit 1;;
  esac
done

log(){ printf "%s %s\n" "[$(date -Iseconds)]" "$*"; }
die(){ log "ERROR: $*"; exit 1; }
confirm(){ if [[ $CONFIRM -eq 1 ]]; then return 0; fi; read -p "$* [y/N]: " ans; [[ "$ans" =~ ^[Yy] ]] || return 1; }

require_root(){ if [[ $EUID -ne 0 ]]; then die "This script must be run as root (sudo)."; fi }
require_root

# detect primary interface
detect_iface(){
  # prefer ip route get
  if ip route get 1.1.1.1 >/dev/null 2>&1; then
    local dev
    dev=$(ip route get 1.1.1.1 2>/dev/null | awk '/dev/ {for(i=1;i<=NF;i++){ if($i=="dev") print $(i+1)}}' | head -n1)
    echo "$dev"
  else
    ip -o link show | awk -F': ' '/state UP/ {print $2; exit}'
  fi
}

IFACE=$(detect_iface || true)
if [[ -z "$IFACE" ]]; then
  log "Could not auto-detect interface. Please run with -i and --persist=0 (temporary IP) or set IFACE env var." 
fi

# detect network backend: ifupdown, systemd-networkd, NetworkManager
detect_network_backend(){
  if command -v nmcli >/dev/null 2>&1 || systemctl is-active --quiet NetworkManager 2>/dev/null; then
    echo "NetworkManager"
    return
  fi
  if [[ -d /etc/systemd/network ]] || systemctl is-active --quiet systemd-networkd 2>/dev/null; then
    echo "systemd-networkd"
    return
  fi
  if [[ -d /etc/network || -d /etc/network/interfaces.d ]]; then
    echo "ifupdown"
    return
  fi
  echo "unknown"
}

BACKEND=$(detect_network_backend)
log "Detected network backend: $BACKEND"

# backups
backup_file(){ local f=$1; if [[ -e $f ]]; then cp -a "$f" "$BACKUP_DIR/" || log "backup failed for $f"; fi }
backup_file /etc/network/interfaces
backup_file /etc/resolv.conf
backup_file /etc/systemd/resolved.conf
backup_file /etc/nginx/sites-available/default

set_temp_ip(){
  if [[ -z "$IP" ]]; then log "No IP provided; skipping temporary IP config"; return 0; fi
  log "Applying temporary IP $IP on $IFACE"
  ip addr flush dev "$IFACE" || true
  if [[ -n "$NETMASK" && "$NETMASK" =~ ^[0-9]+$ ]]; then
    ip addr add "$IP/$NETMASK" dev "$IFACE"
  else
    ip addr add "$IP/24" dev "$IFACE"
  fi
  ip route add default via ${GATEWAY:-$(ip route | awk '/default/ {print $3; exit}') } || true
}

persist_ip_interfaces(){
  # write to /etc/network/interfaces.d/99-ferzpedia.cfg if available
  if [[ ! -d /etc/network/interfaces.d ]]; then
    log "/etc/network/interfaces.d not present; skipping persistent ifupdown config"
    return 1
  fi
  if [[ -z "$IP" || -z "$NETMASK" || -z "$GATEWAY" ]]; then
    die "To make persistent config you must pass -i, -m and -g (IP, NETMASK, GATEWAY)."
  fi

  # helper: convert prefix-length (e.g. 24) to dotted netmask
  prefix_to_netmask(){
    local p=$1
    if [[ "$p" =~ ^[0-9]+$ ]]; then
      if (( p < 0 || p > 32 )); then
        die "Invalid netmask/prefix: $p"
      fi
      if (( p == 0 )); then
        echo "0.0.0.0"; return
      fi
      # compute mask as 32-bit number then split
      local mask=$(( (0xffffffff << (32 - p)) & 0xffffffff ))
      printf "%d.%d.%d.%d" $(( (mask>>24)&255 )) $(( (mask>>16)&255 )) $(( (mask>>8)&255 )) $(( mask&255 ))
    else
      echo "$p"
    fi
  }

  local dotted_netmask
  dotted_netmask=$(prefix_to_netmask "$NETMASK")

  local file="/etc/network/interfaces.d/99-ferzpedia-$IFACE.cfg"
  log "Writing persistent ifupdown config to $file"
  cat > "$file" <<EOF
auto $IFACE
iface $IFACE inet static
    address $IP
    netmask $dotted_netmask
    gateway $GATEWAY
    dns-nameservers ${DNS//,/ }
EOF
  log "Restarting networking (may disrupt SSH)"
  if systemctl is-active --quiet networking; then
    systemctl restart networking || log "networking restart failed"
  else
    ifdown "$IFACE" || true; ifup "$IFACE" || true
  fi
}

persist_systemd_networkd(){
  if [[ -z "$IP" || -z "$NETMASK" || -z "$GATEWAY" ]]; then
    die "To make persistent config for systemd-networkd you must pass -i, -m and -g (IP, NETMASK, GATEWAY)."
  fi
  local netfile="/etc/systemd/network/10-ferzpedia-$IFACE.network"
  mkdir -p /etc/systemd/network
  log "Writing systemd-networkd file $netfile"
  cat > "$netfile" <<EOF
[Match]
Name=$IFACE

[Network]
Address=$IP/$(if [[ $NETMASK =~ ^[0-9]+$ ]]; then echo $NETMASK; else echo $NETMASK; fi)
Gateway=$GATEWAY
DNS=${DNS//,/ }
EOF
  log "Restarting systemd-networkd"
  systemctl restart systemd-networkd || log "systemd-networkd restart failed"
}

persist_networkmanager(){
  if ! command -v nmcli >/dev/null 2>&1; then
    die "NetworkManager not installed or nmcli missing. Cannot persist via NetworkManager."
  fi
  if [[ -z "$IP" || -z "$NETMASK" || -z "$GATEWAY" ]]; then
    die "To make persistent config for NetworkManager you must pass -i, -m and -g (IP, NETMASK, GATEWAY)."
  fi
  local conn_name="ferzpedia-$IFACE"
  # delete existing connection with same name
  nmcli -t -f NAME connection show | grep -q "^$conn_name$" && nmcli connection delete "$conn_name" || true
  log "Creating NetworkManager connection $conn_name"
  if [[ $NETMASK =~ ^[0-9]+$ ]]; then
    nmcli connection add type ethernet ifname "$IFACE" con-name "$conn_name" ipv4.addresses "$IP/$NETMASK" ipv4.gateway "$GATEWAY" ipv4.dns "${DNS//,/ }" ipv4.method manual
  else
    # assume dotted netmask
    nmcli connection add type ethernet ifname "$IFACE" con-name "$conn_name" ipv4.addresses "$IP/$NETMASK" ipv4.gateway "$GATEWAY" ipv4.dns "${DNS//,/ }" ipv4.method manual
  fi
  nmcli connection up "$conn_name" || log "nmcli up failed for $conn_name"
}

preflight_check(){
  log "Running preflight checks (non-destructive)"
  echo
  echo "1) Interface & routing"
  ip -br addr show $IFACE || ip -br addr show
  echo
  echo "Default route:"
  ip route show default || true
  echo
  echo "2) DNS / Domain checks"
  if [[ -n "$DOMAIN" ]]; then
    if command -v dig >/dev/null 2>&1; then
      dig +short A "$DOMAIN" || true
    elif command -v host >/dev/null 2>&1; then
      host "$DOMAIN" || true
    else
      getent hosts "$DOMAIN" || true
    fi
    echo "(Check above: domain should point to the VM IP if you want Let's Encrypt)"
  else
    echo "No domain provided; skipping domain DNS checks"
  fi
  echo
  echo "3) Local port checks (on VM)"
  ss -tlnp | egrep ':80\s|:443\s' || true
  curl -I --connect-timeout 3 http://127.0.0.1 || true
  curl -I --connect-timeout 3 https://127.0.0.1 || true
  echo
  echo "4) Environment hints"
  # heuristic for VirtualBox NAT default 10.0.2.15
  local addrs
  addrs=$(ip -4 -o addr show scope global | awk '{print $4}')
  echo "Global IPv4 addresses: $addrs"
  if echo "$addrs" | grep -q '^10\.0\.2\.'; then
    echo "Heuristic: VM may be VirtualBox NAT (10.0.2.x). If so, you need port forwarding on host for 80/443."
  fi
  if echo "$addrs" | grep -q '^192\.168\.56\.'; then
    echo "Heuristic: VM likely VirtualBox host-only (192.168.56.x). Use bridged mode or adjust host networking for external access."
  fi
  echo
  echo "5) Certbot readiness"
  if command -v certbot >/dev/null 2>&1; then
    echo "certbot present"
  else
    echo "certbot NOT present - script will attempt to install it when requested"
  fi
  echo
  echo "Preflight done. Review outputs above. If you plan to make persistent network changes, ensure you have VM snapshot or console access in case SSH disconnects."
}

configure_dns(){
  if [[ -z "$DNS" ]]; then log "No DNS provided; skipping DNS config"; return 0; fi
  IFS=',' read -r -a dnsarr <<< "$DNS"
  # prefer systemd-resolved
  if systemctl is-active --quiet systemd-resolved; then
    backup_file /etc/systemd/resolved.conf
    log "Configuring systemd-resolved"
    sed -i.bak '/^DNS=/d;/^FallbackDNS=/d' /etc/systemd/resolved.conf 2>/dev/null || true
    printf "[Resolve]\nDNS=%s\n" "${dnsarr[*]}" > /etc/systemd/resolved.conf
    systemctl restart systemd-resolved
    ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  elif command -v resolvconf >/dev/null 2>&1; then
    log "Configuring resolvconf"
    for d in "${dnsarr[@]}"; do :; done
    echo "nameserver ${dnsarr[0]}" > /etc/resolvconf/resolv.conf.d/head
    resolvconf -u || true
  else
    log "Writing /etc/resolv.conf (may be overwritten by network manager)"
    { for d in "${dnsarr[@]}"; do echo "nameserver $d"; done } > /etc/resolv.conf
  fi
}

install_nginx(){
  log "Installing nginx and utilities"
  apt-get update -y
  apt-get install -y nginx curl ca-certificates openssl
}

setup_webroot(){
  local webroot="/var/www/ferzpedia_site"
  mkdir -p "$webroot"
  cat > "$webroot/index.html" <<HTML
<html>
  <head><title>it works!</title></head>
  <body>
    <h1>it works!</h1>
    <p>Served by FERZPEDIA automated setup ($TIMESTAMP)</p>
  </body>
</html>
HTML
  chown -R www-data:www-data "$webroot"
  echo "$webroot"
}

configure_nginx(){
  local webroot=$1
  local siteconf="/etc/nginx/sites-available/ferzpedia.conf"
  log "Creating nginx site config $siteconf"
  cat > "$siteconf" <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${DOMAIN:-_};
    root $webroot;
    index index.html;
    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
  ln -sf "$siteconf" /etc/nginx/sites-enabled/ferzpedia.conf
  # remove default link to avoid conflicts
  if [[ -e /etc/nginx/sites-enabled/default ]]; then rm -f /etc/nginx/sites-enabled/default; fi
  nginx -t
}

obtain_lets_encrypt(){
  if [[ -z "$DOMAIN" ]]; then die "Let's Encrypt requires -D DOMAIN and domain must point to this machine."; fi
  log "Attempting to obtain certificate for $DOMAIN via certbot"
  apt-get install -y certbot python3-certbot-nginx || true
  if certbot --nginx -n --agree-tos --email "${EMAIL:-admin@${DOMAIN}}" -d "$DOMAIN"; then
    log "Let's Encrypt certificate obtained"
    return 0
  else
    log "Certbot failed or not possible; falling back to self-signed"
    return 1
  fi
}

create_self_signed(){
  # Accept optional params: domain, webroot
  local domain=${1:-${DOMAIN:-localhost}}
  local webroot=${2:-/var/www/ferzpedia_site}
  local certdir=/etc/ssl/ferzpedia
  mkdir -p "$certdir"
  local key=$certdir/ferzpedia.key
  local cert=$certdir/ferzpedia.crt
  log "Creating self-signed certificate $cert for CN=$domain"
  openssl req -x509 -nodes -days 365 -newkey rsa:2048 -subj "/CN=${domain}" -keyout "$key" -out "$cert"
  # write ssl snippet
  mkdir -p /etc/nginx/snippets
  cat > /etc/nginx/snippets/ferzpedia-ssl.conf <<EOF
ssl_certificate $cert;
ssl_certificate_key $key;
ssl_protocols TLSv1.2 TLSv1.3;
ssl_prefer_server_ciphers on;
EOF
  # Append a 443 server block to the existing site file (or create if missing)
  local siteconf=/etc/nginx/sites-available/ferzpedia.conf
  if [[ ! -f $siteconf ]]; then
    log "$siteconf missing; creating minimal http block first"
    cat > "$siteconf" <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${domain:-_};
    root $webroot;
    index index.html;
}
EOF
  fi
  cat >> "$siteconf" <<EOF

server {
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    server_name ${domain:-_};
    root $webroot;
    index index.html;
    include /etc/nginx/snippets/ferzpedia-ssl.conf;
}
EOF
}

open_firewall(){
  if command -v ufw >/dev/null 2>&1; then
    log "Configuring UFW: allow 'Nginx Full'"
    ufw allow OpenSSH || true
    ufw allow 'Nginx Full' || true
    if ufw status | grep -q inactive; then
      if confirm "Enable UFW firewall now?"; then
        ufw --force enable || true
      fi
    fi
  else
    log "ufw not installed; skipping firewall config"
  fi
}

# ---------- Main flow ----------
log "Starting FERZPEDIA automated setup"

if [[ "$PRE_FLIGHT" -eq 1 ]]; then
  preflight_check
  exit 0
fi

if [[ -n "$IP" ]]; then
  if [[ $PERSIST -eq 1 ]]; then
    log "Will attempt persistent config using backend: $BACKEND"
    case "$BACKEND" in
      ifupdown)
        persist_ip_interfaces || (log "Persistent ifupdown failed; applying temporary IP" && set_temp_ip)
        ;;
      systemd-networkd)
        persist_systemd_networkd || (log "systemd-networkd persist failed; applying temporary IP" && set_temp_ip)
        ;;
      NetworkManager)
        persist_networkmanager || (log "NetworkManager persist failed; applying temporary IP" && set_temp_ip)
        ;;
      *)
        log "Unknown network backend; applying temporary IP"
        set_temp_ip
        ;;
    esac
  else
    set_temp_ip
  fi
fi

configure_dns

install_nginx
WEBROOT=$(setup_webroot)
configure_nginx "$WEBROOT"

# HTTPS handling
if [[ "$HTTPS_MODE" == "letsencrypt" || "$HTTPS_MODE" == "auto" ]]; then
  if [[ -n "$DOMAIN" ]]; then
    if obtain_lets_encrypt; then
      log "HTTPS configured with Let's Encrypt"
    else
      log "Let's Encrypt failed"
      if [[ "$HTTPS_MODE" == "letsencrypt" ]]; then die "Let's Encrypt requested and failed"; fi
      create_self_signed
    fi
  else
    log "No domain provided; creating self-signed certificate"
    create_self_signed
  fi
else
  create_self_signed
fi

systemctl restart nginx || nginx -s reload || true

open_firewall

# quick verification
log "Verifying HTTP (local)"
if command -v curl >/dev/null 2>&1; then
  curl -I --connect-timeout 5 http://127.0.0.1 || true
  curl -I --connect-timeout 5 https://127.0.0.1 || true
fi

cat <<EOF

Setup finished. Check the following:
 - HTTP: http://<VM-IP>/ should show page with 'it works!'
 - If domain and Let's Encrypt used: https://$DOMAIN/
 - If using NAT in VirtualBox/Oracle: ensure port forwarding for 80 and 443 to VM.

Backups saved to: $BACKUP_DIR
Creator: FERZPEDIA
EOF

exit 0
