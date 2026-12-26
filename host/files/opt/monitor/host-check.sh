#!/bin/bash
# Host checks Gatus can't do from inside Docker. Pushes each result to Gatus
# (group "host"); Gatus does the alerting.
#   host-check.sh        disk, failed units, backup, reboot, ssh  (host-check.timer, every 10 min)
#   host-check.sh nas    NAS media + cloud mounts            (nas-check.timer, every 3 h,
#                        so the NAS isn't kept awake by monitoring)
#   host-check.sh integrity  installed system files unchanged (integrity-check.timer, daily)
set -u
TOKEN=$(cat /opt/secrets/gatus-push-token)
IP=$(docker inspect -f '{{.NetworkSettings.Networks.gateway.IPAddress}}' gatus 2>/dev/null)
[ -n "$IP" ] || { echo "gatus container not found" >&2; exit 1; }
API=http://$IP:8080/api/v1/endpoints

push() { # name ok(true/false) error-text
  curl -fsS -m 10 -o /dev/null -X POST -H "Authorization: Bearer $TOKEN" \
    --url-query "success=$2" --url-query "error=$3" "$API/host_$1/external" \
    || echo "push $1 failed" >&2
}

if [ "${1:-}" = nas ]; then
  # NAS media: listing a folder also triggers the automount
  if timeout 15 ls /mnt/nas/media/Movies >/dev/null 2>&1; then push nas-mount true ""
  else push nas-mount false "/mnt/nas/media/Movies not readable"; fi
  # Nextcloud's user files: fails too while the encrypted share is still locked after a NAS reboot
  if timeout 15 ls /mnt/nas/cloud/Shared >/dev/null 2>&1; then push nas-cloud true ""
  else push nas-cloud false "/mnt/nas/cloud/Shared not readable (NAS off or share locked?)"; fi
  exit 0
fi

if [ "${1:-}" = integrity ]; then
  # Every file installed by a Debian package must still match Debian's
  # checksum. Config files are left out (they are changed on purpose);
  # updates don't trigger this, the checksums are updated with them.
  changed=$(debsums -s 2>&1 | head -5 | paste -sd' ')
  if [ -z "$changed" ]; then push integrity true ""
  else push integrity false "changed system files: $changed"; fi
  exit 0
fi

# 1) Disk: root filesystem (Docker data lives there too) below 85 %
use=$(df --output=pcent / | tail -1 | tr -dc 0-9)
if [ "$use" -lt 85 ]; then push disk true ""; else push disk false "root filesystem ${use}% full"; fi

# 2) Any failed systemd unit
failed=$(systemctl --failed --no-legend --plain | awk '{print $1}' | paste -sd' ')
if [ -z "$failed" ]; then push failed-units true ""; else push failed-units false "failed: $failed"; fi

# 3) Backup: timer fired in the last 26 h and the last run did not fail
# Persistent=true timers keep a stamp file; its mtime is the last time the timer fired.
last=$(stat -c %Y /var/lib/systemd/timers/stamp-restic-backup.timer 2>/dev/null || echo 0)
age=$(( ( $(date +%s) - last ) / 3600 ))
result=$(systemctl show restic-backup.service -P Result)
if [ "$age" -lt 26 ] && [ "$result" = success ]; then push backup true ""
else push backup false "last backup ${age}h ago, result: $result"; fi

# 4) Reboot needed: a newer kernel is installed than the one running
newest=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' | sed 's/^vmlinuz-//' | sort -V | tail -1)
if [ "$newest" = "$(uname -r)" ]; then push reboot true ""
else push reboot false "kernel $newest installed, running $(uname -r): reboot when convenient"; fi

# 5) SSH: fewer than 5 rejected logins in the last 10 min (keys only, so any of
#    these means a wrong key, an unknown user or a scan from inside LAN/VPN)
fails=$(journalctl -u ssh --since -10min -o cat 2>/dev/null \
  | grep -cE 'Invalid user|Failed (password|publickey)|Connection closed by authenticating user|maximum authentication attempts' || true)
if [ "$fails" -lt 5 ]; then push ssh-failures true ""
else push ssh-failures false "$fails rejected SSH logins in the last 10 min"; fi
