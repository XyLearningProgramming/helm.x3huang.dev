#!/usr/bin/env bash
# Install the mail-auth fail2ban jail on the k3s SERVER node (the one that holds
# /var/log/mail). Run as root:  sudo bash install.sh
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "run as root (sudo bash $0)"; exit 1; }
iptables -w -t raw -S PREROUTING >/dev/null || { echo "iptables raw table unavailable"; exit 1; }
[ -r /var/log/mail/mail.log ] || { echo "/var/log/mail/mail.log missing - run on the server node"; exit 1; }

install -m 0644 mail-auth.conf        /etc/fail2ban/filter.d/mail-auth.conf
install -m 0644 iptables-raw-mail.conf /etc/fail2ban/action.d/iptables-raw-mail.conf
install -m 0644 mail.local            /etc/fail2ban/jail.d/mail.local

fail2ban-regex /var/log/mail/mail.log /etc/fail2ban/filter.d/mail-auth.conf | tail -8
fail2ban-client -t
systemctl reload fail2ban || systemctl restart fail2ban
sleep 3
fail2ban-client status
fail2ban-client status mail-auth
fail2ban-client get sshd ignoreip >/dev/null 2>&1 && fail2ban-client status sshd || true
iptables -w -t raw -S PREROUTING | grep f2b- || true
