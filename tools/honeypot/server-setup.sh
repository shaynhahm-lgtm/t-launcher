#!/usr/bin/env bash
# Secure Front bait server (honeypot) setup.
#
# Run on a FRESH Ubuntu 24.04 cloud server that you rent and own. It:
#   - installs Cowrie, a well-known SSH/Telnet honeypot (fake shell, nothing real behind it)
#   - moves YOUR real SSH login to a back door port (default 22222), key-only
#   - firewalls everything else, and limits what the bait itself can send out
#   - sends alerts and 15-minute log batches to your phone (ntfy) as they happen,
#     so if someone wrecks the box you still have what it caught
#
# Phase 1 (this script): bait listens on 2222/2223, your SSH stays on 22 AND 22222.
# Phase 2 (`sudo honeypot activate`, run while logged in on port 22222): port 22 and 23
# go to the bait and your login is 22222 only. You can't lock yourself out by running this.
#
# Usage (as a user with sudo, or root):
#   sudo bash server-setup.sh --topic YOUR-NTFY-TOPIC [--admin-port 22222] [--admin-user ubuntu]
#        [--allow-downloads]   let the bait slowly fetch files attackers try to download (off by default:
#                              the bait then sends nothing out at all except answers to whoever knocks)
set -euo pipefail

BASE="${HP_BASE:-https://raw.githubusercontent.com/shaynhahm-lgtm/t-launcher/full/tools/honeypot}"
TOPIC=""
ADMIN_PORT=22222
ADMIN_USER="${SUDO_USER:-root}"
NTFY="https://ntfy.sh"
TZ_NAME="America/Los_Angeles"
ALLOW_DOWNLOADS=0
COWRIE_SPEC='cowrie>=3.1,<4'

say()  { printf '\033[1;32m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!!  %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mXX  %s\033[0m\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --topic) TOPIC="${2:-}"; shift 2 ;;
    --admin-port) ADMIN_PORT="${2:-}"; shift 2 ;;
    --admin-user) ADMIN_USER="${2:-}"; shift 2 ;;
    --ntfy) NTFY="${2:-}"; shift 2 ;;
    --tz) TZ_NAME="${2:-}"; shift 2 ;;
    --allow-downloads) ALLOW_DOWNLOADS=1; shift ;;
    -h|--help) sed -n 2,20p "$0"; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

# ── checks ────────────────────────────────────────────────────────────────
[ "$(id -u)" = 0 ] || die "Run this with sudo."
. /etc/os-release 2>/dev/null || true
[ "${ID:-}" = ubuntu ] || warn "This was made for Ubuntu 24.04; you're on ${PRETTY_NAME:-unknown}. Trying anyway."
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' \
  || die "Python 3.11+ needed (Ubuntu 24.04 has it). Pick the Ubuntu 24.04 image when you make the server."
case "$ADMIN_PORT" in ''|*[!0-9]*) die "--admin-port must be a number" ;; esac
[ "$ADMIN_PORT" -ge 1024 ] && [ "$ADMIN_PORT" -le 65535 ] || die "--admin-port must be 1024-65535"
case "$ADMIN_PORT" in 2222|2223) die "--admin-port can't be 2222 or 2223 (the bait uses those)" ;; esac
id "$ADMIN_USER" >/dev/null 2>&1 || die "No user called $ADMIN_USER on this server."
ADMIN_HOME="$(getent passwd "$ADMIN_USER" | cut -d: -f6)"
grep -qE '^(ssh-|ecdsa-|sk-)' "$ADMIN_HOME/.ssh/authorized_keys" 2>/dev/null \
  || die "No SSH key found for $ADMIN_USER. Stopping so you don't get locked out (password logins get switched off)."
if [ -z "$TOPIC" ]; then
  TOPIC="sf-bait-$(tr -dc 'a-z0-9' </dev/urandom | head -c 16)"
  warn "No --topic given. Made one: $TOPIC (subscribe to it in the ntfy app)."
fi
[[ "$TOPIC" =~ ^[A-Za-z0-9_-]{8,64}$ ]] || die "Topic must be 8-64 letters, numbers, - or _"
NTFY="${NTFY%/}"

export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l

# ── packages ──────────────────────────────────────────────────────────────
say "Installing packages (a few minutes on a small server)..."
apt-get update -q
apt-get install -y -q python3-venv python3-pip libssl-dev libffi-dev build-essential \
  libpython3-dev iptables curl ca-certificates unattended-upgrades >/dev/null
systemctl enable --now unattended-upgrades >/dev/null 2>&1 || true

# Small servers (512 MB) need a little swap for pip.
if [ "$(awk '/MemTotal/{print $2}' /proc/meminfo)" -lt 1600000 ] && [ "$(swapon --noheadings | wc -l)" = 0 ]; then
  say "Adding 1 GB swap (small server)..."
  fallocate -l 1G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none
  chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

# ── users ─────────────────────────────────────────────────────────────────
id cowrie >/dev/null 2>&1 || useradd --system --home-dir /opt/cowrie --create-home --shell /usr/sbin/nologin cowrie
id hpship >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin hpship
usermod -aG cowrie hpship
chmod 750 /opt/cowrie

# ── Cowrie ────────────────────────────────────────────────────────────────
say "Installing Cowrie (the bait)..."
runuser -u cowrie -- bash -c "cd /opt/cowrie && { [ -x cowrie-env/bin/cowrie ] || python3 -m venv cowrie-env; } \
  && cowrie-env/bin/python -m pip install -q --upgrade pip \
  && cowrie-env/bin/python -m pip install -q '$COWRIE_SPEC' \
  && { [ -f etc/cowrie.cfg ] || cowrie-env/bin/cowrie init >/dev/null; }"

# Random, ordinary-looking hostname (Cowrie's default "svr04" gives the bait away).
FAKE_HOST="$(shuf -n1 -e web-prod-01 web-prod-02 app01 db-backup api-gw-2 nas01 build-03 vps-node4)"
cat > /opt/cowrie/etc/cowrie.cfg <<EOF
# Secure Front bait settings. Only changes from Cowrie's defaults live here.
[honeypot]
hostname = $FAKE_HOST
# If downloads are allowed (--allow-downloads), files are kept (never run), up to 5 MB.
download_limit_size = 5242880
# Close idle bait sessions.
interactive_timeout = 180
authentication_timeout = 120

[ssh]
enabled = true
listen_endpoints = tcp:2222:interface=0.0.0.0
# No tunnels: the bait must never become a proxy for someone else's traffic.
forwarding = false
forward_redirect = false
forward_tunnel = false

[telnet]
enabled = true
listen_endpoints = tcp:2223:interface=0.0.0.0

[output_jsonlog]
enabled = true
EOF
chown cowrie:cowrie /opt/cowrie/etc/cowrie.cfg
chmod 640 /opt/cowrie/etc/cowrie.cfg

cat > /etc/systemd/system/cowrie.service <<'EOF'
[Unit]
Description=Secure Front bait (Cowrie SSH/Telnet honeypot)
After=network-online.target honeypot-fw.service
Wants=network-online.target

[Service]
User=cowrie
Group=cowrie
WorkingDirectory=/opt/cowrie
Environment=COWRIE_STDOUT=yes
Environment=PATH=/opt/cowrie/cowrie-env/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/cowrie/cowrie-env/bin/cowrie start
Restart=always
RestartSec=10
NoNewPrivileges=yes
ProtectSystem=strict
ReadWritePaths=/opt/cowrie
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryMax=350M
CPUQuota=60%
TasksMax=200

[Install]
WantedBy=multi-user.target
EOF

# ── config + helpers ──────────────────────────────────────────────────────
mkdir -p /etc/honeypot /usr/local/lib/honeypot
PHASE=1
[ -f /etc/honeypot/honeypot.conf ] && PHASE="$(sed -n 's/^PHASE=//p' /etc/honeypot/honeypot.conf | head -1)"
case "$PHASE" in 1|2) ;; *) PHASE=1 ;; esac
cat > /etc/honeypot/honeypot.conf <<EOF
# Secure Front bait server settings
TOPIC=$TOPIC
NTFY=$NTFY
ADMIN_PORT=$ADMIN_PORT
ADMIN_USER=$ADMIN_USER
TZ=$TZ_NAME
PHASE=$PHASE
ALLOW_DOWNLOADS=$ALLOW_DOWNLOADS
EOF
chown root:hpship /etc/honeypot/honeypot.conf
chmod 640 /etc/honeypot/honeypot.conf

say "Getting the log shipper..."
if [ -n "${HP_LOCAL:-}" ] && [ -f "$(dirname "$0")/shipper.py" ]; then
  install -m 755 "$(dirname "$0")/shipper.py" /usr/local/lib/honeypot/shipper.py
else
  curl -fsSL "$BASE/shipper.py" -o /usr/local/lib/honeypot/shipper.py.new
  python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' /usr/local/lib/honeypot/shipper.py.new \
    || die "Downloaded shipper.py is broken; try again in a minute."
  install -m 755 /usr/local/lib/honeypot/shipper.py.new /usr/local/lib/honeypot/shipper.py
  rm -f /usr/local/lib/honeypot/shipper.py.new
fi

cat > /etc/systemd/system/honeypot-ship.service <<'EOF'
[Unit]
Description=Secure Front bait log shipper (alerts + log batches to ntfy)
After=network-online.target cowrie.service
Wants=network-online.target

[Service]
User=hpship
Group=hpship
SupplementaryGroups=cowrie
ExecStart=/usr/bin/python3 /usr/local/lib/honeypot/shipper.py run
StateDirectory=hpship
Restart=always
RestartSec=15
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
MemoryMax=120M

[Install]
WantedBy=multi-user.target
EOF

# ── firewall ──────────────────────────────────────────────────────────────
cat > /usr/local/sbin/honeypot-fw <<'FWEOF'
#!/usr/bin/env bash
# Applies the bait server firewall from /etc/honeypot/honeypot.conf in one step.
set -euo pipefail
. /etc/honeypot/honeypot.conf
A="$ADMIN_PORT"
v4="$(mktemp)"; v6="$(mktemp)"; trap 'rm -f "$v4" "$v6"' EXIT
{
  echo '*nat'
  echo ':PREROUTING ACCEPT [0:0]'; echo ':INPUT ACCEPT [0:0]'; echo ':OUTPUT ACCEPT [0:0]'; echo ':POSTROUTING ACCEPT [0:0]'
  if [ "$PHASE" = 2 ]; then
    echo '-A PREROUTING -p tcp --dport 22 -j REDIRECT --to-ports 2222'
    echo '-A PREROUTING -p tcp --dport 23 -j REDIRECT --to-ports 2223'
  fi
  echo 'COMMIT'
  echo '*filter'
  echo ':INPUT DROP [0:0]'; echo ':FORWARD DROP [0:0]'; echo ':OUTPUT ACCEPT [0:0]'; echo ':HP_OUT - [0:0]'
  echo '-A INPUT -i lo -j ACCEPT'
  echo '-A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT'
  echo '-A INPUT -m conntrack --ctstate INVALID -j DROP'
  echo '-A INPUT -p icmp -m limit --limit 5/second -j ACCEPT'
  echo '-A INPUT -p udp --sport 67 --dport 68 -j ACCEPT'
  echo "-A INPUT -p tcp --dport $A -m conntrack --ctstate NEW -m hashlimit --hashlimit-name hpadmin --hashlimit-mode srcip --hashlimit-upto 6/minute --hashlimit-burst 10 -j ACCEPT"
  [ "$PHASE" = 1 ] && echo '-A INPUT -p tcp --dport 22 -j ACCEPT'
  echo '-A INPUT -p tcp --dport 2222 -j ACCEPT'
  echo '-A INPUT -p tcp --dport 2223 -j ACCEPT'
  # What the bait itself may send out: answers to whoever knocks. With ALLOW_DOWNLOADS=1, also
  # name lookups and slow web downloads (6 a minute). Nothing else, ever.
  echo '-A OUTPUT -m owner --uid-owner cowrie -j HP_OUT'
  echo '-A HP_OUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT'
  if [ "${ALLOW_DOWNLOADS:-0}" = 1 ]; then
    echo '-A HP_OUT -p udp --dport 53 -m hashlimit --hashlimit-name hpdns --hashlimit-upto 30/minute --hashlimit-burst 30 -j ACCEPT'
    echo '-A HP_OUT -p tcp --dport 53 -m hashlimit --hashlimit-name hpdnst --hashlimit-upto 30/minute --hashlimit-burst 30 -j ACCEPT'
    echo '-A HP_OUT -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -m hashlimit --hashlimit-name hpdl --hashlimit-upto 6/minute --hashlimit-burst 10 -j ACCEPT'
  fi
  echo '-A HP_OUT -m limit --limit 3/minute -j LOG --log-prefix "hp-out-blocked: "'
  echo '-A HP_OUT -j REJECT'
  echo 'COMMIT'
} > "$v4"
{
  echo '*filter'
  echo ':INPUT DROP [0:0]'; echo ':FORWARD DROP [0:0]'; echo ':OUTPUT ACCEPT [0:0]'
  echo '-A INPUT -i lo -j ACCEPT'
  echo '-A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT'
  echo '-A INPUT -p ipv6-icmp -j ACCEPT'
  echo '-A INPUT -p udp --sport 547 --dport 546 -j ACCEPT'
  echo "-A INPUT -p tcp --dport $A -j ACCEPT"
  [ "$PHASE" = 1 ] && echo '-A INPUT -p tcp --dport 22 -j ACCEPT'
  echo '-A OUTPUT -m owner --uid-owner cowrie ! -o lo -m conntrack --ctstate NEW -j REJECT'
  echo 'COMMIT'
} > "$v6"
iptables-restore --test < "$v4"
iptables-restore < "$v4"
if command -v ip6tables-restore >/dev/null 2>&1 && [ -e /proc/net/if_inet6 ]; then
  ip6tables-restore --test < "$v6" && ip6tables-restore < "$v6" || echo "ip6tables rules not applied (no IPv6?)"
fi
echo "Firewall set (phase $PHASE, admin port $A)."
FWEOF
chmod 755 /usr/local/sbin/honeypot-fw

cat > /etc/systemd/system/honeypot-fw.service <<'EOF'
[Unit]
Description=Secure Front bait server firewall
DefaultDependencies=no
After=local-fs.target systemd-modules-load.service
Before=network-pre.target shutdown.target
Wants=network-pre.target
Conflicts=shutdown.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/honeypot-fw

[Install]
WantedBy=multi-user.target
EOF

# Other firewall tools would fight ours. Oracle's images ship strict iptables rules that
# block everything but port 22; ufw may be on elsewhere.
if command -v ufw >/dev/null 2>&1 && grep -q 'Status: active' <<<"$(ufw status 2>/dev/null)"; then
  say "Turning off ufw (this server uses its own firewall now)..."
  ufw --force disable >/dev/null
fi
if systemctl is-enabled netfilter-persistent >/dev/null 2>&1; then
  say "Turning off the image's saved iptables rules (replaced by the bait firewall)..."
  systemctl disable netfilter-persistent >/dev/null 2>&1 || true
fi

# ── your real SSH login ───────────────────────────────────────────────────
write_sshd() {  # $1 = "both" (22 + admin) or "admin"
  {
    echo "# Secure Front: your real login. Key only, no passwords."
    [ "$1" = both ] && echo "Port 22"
    echo "Port $ADMIN_PORT"
    echo "PasswordAuthentication no"
    echo "KbdInteractiveAuthentication no"
    echo "PermitRootLogin prohibit-password"
    echo "PubkeyAuthentication yes"
    echo "MaxAuthTries 3"
    echo "LoginGraceTime 20"
    echo "X11Forwarding no"
  } > /etc/ssh/sshd_config.d/00-securefront.conf
}

use_plain_sshd() {
  # Ubuntu 24.04 starts SSH through a systemd socket, which ignores Port lines until a
  # reload dance. Run sshd as a normal service instead so port changes are simple and sure.
  if systemctl is-enabled --quiet ssh.socket 2>/dev/null || systemctl is-active --quiet ssh.socket 2>/dev/null; then
    systemctl disable --now ssh.socket >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/ssh.service.d/00-socket.conf /etc/systemd/system/ssh.socket.d/addresses.conf
    systemctl daemon-reload
  fi
  systemctl enable ssh.service >/dev/null 2>&1 || true
}

reload_sshd() {
  sshd -t || return 1
  use_plain_sshd
  systemctl restart ssh.service 2>/dev/null || systemctl restart sshd.service || return 1
  sleep 2
  [ -n "$(ss -ltnH "sport = :$ADMIN_PORT")" ]
}

say "Moving your real SSH login to port $ADMIN_PORT (port 22 keeps working until you activate)..."
cp -a /etc/ssh/sshd_config.d/00-securefront.conf /root/00-securefront.conf.bak 2>/dev/null || true
if [ "$PHASE" = 2 ]; then write_sshd admin; else write_sshd both; fi
if ! reload_sshd; then
  rm -f /etc/ssh/sshd_config.d/00-securefront.conf
  reload_sshd || true
  die "SSH didn't come up on port $ADMIN_PORT. Put things back as they were; nothing else changed for your login."
fi

# ── the `honeypot` command ────────────────────────────────────────────────
cat > /usr/local/sbin/honeypot <<'HPEOF'
#!/usr/bin/env bash
# honeypot status | recent [hours] | activate | test | export | off | on | fw
set -euo pipefail
. /etc/honeypot/honeypot.conf
SHIP=/usr/local/lib/honeypot/shipper.py
[ "$(id -u)" = 0 ] || { echo "Run with sudo: sudo honeypot ${1:-status}"; exit 1; }
need_root() { :; }
case "${1:-status}" in
  status)
    echo "Bait server · phase $PHASE · your login port $ADMIN_PORT · alert topic $TOPIC"
    for s in cowrie honeypot-ship honeypot-fw; do printf '  %-15s %s\n' "$s" "$(systemctl is-active $s)"; done
    df -h / | awk 'NR==2{print "  disk used      "$5" of "$2}'
    runuser -u hpship -- python3 "$SHIP" report 24 --short ;;
  recent)
    runuser -u hpship -- python3 "$SHIP" report "${2:-24}" ;;
  test)
    need_root test
    runuser -u hpship -- python3 "$SHIP" test ;;
  export)
    need_root export
    tar -C /opt/cowrie/var/log/cowrie -czf - . ;;
  activate)
    need_root activate
    if [ "$PHASE" = 2 ]; then echo "Already active: ports 22 and 23 go to the bait."; exit 0; fi
    if [ -z "$(ss -tnH state established "( sport = :$ADMIN_PORT )")" ]; then
      echo "Log in on port $ADMIN_PORT first, then run this. (That proves the back door works, so you can't lock yourself out.)"
      exit 1
    fi
    sed -i 's/^PHASE=.*/PHASE=2/' /etc/honeypot/honeypot.conf
    /usr/local/sbin/honeypot-fw
    {
      echo "# Secure Front: your real login. Key only, no passwords."
      echo "Port $ADMIN_PORT"
      echo "PasswordAuthentication no"
      echo "KbdInteractiveAuthentication no"
      echo "PermitRootLogin prohibit-password"
      echo "PubkeyAuthentication yes"
      echo "MaxAuthTries 3"
      echo "LoginGraceTime 20"
      echo "X11Forwarding no"
    } > /etc/ssh/sshd_config.d/00-securefront.conf
    if sshd -t; then
      systemctl reload ssh.service 2>/dev/null || systemctl restart ssh.service 2>/dev/null || true
    else
      echo "SSH config check failed; your login stays on port 22 and $ADMIN_PORT."
    fi
    systemctl restart honeypot-ship
    echo "Bait is live: ports 22 (SSH) and 23 (Telnet) now go to the bait. Your login is port $ADMIN_PORT only." ;;
  off)
    need_root off
    systemctl stop cowrie
    echo "Bait stopped. Start it again: sudo honeypot on" ;;
  on)
    need_root on
    systemctl start cowrie
    echo "Bait running." ;;
  fw)
    need_root fw
    /usr/local/sbin/honeypot-fw ;;
  *) sed -n 2p "$0" ;;
esac
HPEOF
chmod 755 /usr/local/sbin/honeypot

# ── start ─────────────────────────────────────────────────────────────────
say "Starting the firewall, the bait and the log shipper..."
systemctl daemon-reload
systemctl enable --now honeypot-fw.service >/dev/null
systemctl restart honeypot-fw.service
systemctl enable cowrie.service honeypot-ship.service >/dev/null
systemctl restart cowrie.service
sleep 5
systemctl restart honeypot-ship.service
sleep 3

ok=1
for s in honeypot-fw cowrie honeypot-ship; do
  systemctl is-active --quiet "$s" || { warn "$s isn't running: journalctl -u $s -n 30"; ok=0; }
done

IP="$(curl -fsS4 --max-time 8 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')"
echo
if [ "$ok" = 1 ]; then say "Bait server set up (phase $PHASE)."; else warn "Set up with problems; see above."; fi
echo "  Alerts go to ntfy topic: $TOPIC"
echo "  Your login from now on:   ssh -p $ADMIN_PORT $ADMIN_USER@$IP"
if [ "$PHASE" = 1 ]; then
  echo
  echo "Last step: log in on port $ADMIN_PORT and run:  sudo honeypot activate"
  echo "(Secure Front on your phone does this for you.)"
  echo "On Oracle Cloud, first allow TCP ports $ADMIN_PORT and 23 in the VCN security list."
fi
