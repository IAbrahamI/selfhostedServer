#!/bin/bash
# Sandbox VM: one disposable VM for game servers, labs, CTFs ... (see README.md).
#
#   sudo ./sandbox.sh build-base        build the locked base image (once, or to refresh it)
#   sudo ./sandbox.sh new <profile>     start a project: fresh layer on the base + profile settings
#   sudo ./sandbox.sh start | stop      start / shut down the project VM
#   sudo ./sandbox.sh ssh               admin shell in the VM (only from the server)
#   sudo ./sandbox.sh tailscale         connect the VM to your Tailscale (done by "new" if the key exists)
#   sudo ./sandbox.sh friends           open the profile's friend ports, make the guest login, show what to send
#   sudo ./sandbox.sh backup            save the profile's BACKUP_PATHS to the server (also nightly)
#   sudo ./sandbox.sh reset             end the project: VM and its layer are deleted
#   sudo ./sandbox.sh status | acl      show state and all VMs | print the Tailscale policy for the profile
#   sudo ./sandbox.sh boot              used by sandbox.service at boot
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
IMG_DIR=/var/lib/libvirt/images/sandbox
STATE_DIR=/var/lib/sandbox
BACKUP_DIR=$STATE_DIR/backups
KEY=/opt/secrets/sandbox_ssh_ed25519
TS_KEY=/opt/secrets/tailscale-sandbox-key   # optional: Tailscale OAuth secret, may only add tag:sandbox devices
VM=sandbox
NET=sandbox
BRIDGE=sbx0
VM_IP=10.99.0.10
VM_MAC=52:54:00:99:00:10   # fixed: base/network-config.yaml finds the network card by it
BASE=$IMG_DIR/base.qcow2
LAYER=$IMG_DIR/layer.qcow2
SEED=$IMG_DIR/seed.iso
BUILD_LOG=/var/log/libvirt/qemu/sandbox-base-console.log
DEBIAN_URL=https://cloud.debian.org/images/cloud/trixie/latest
DEBIAN_IMG=debian-13-genericcloud-amd64.qcow2
export LIBVIRT_DEFAULT_URI=qemu:///system

die()  { echo "error: $*" >&2; exit 1; }
info() { echo "== $*"; }
[ "$(id -u)" = 0 ] || die "run with sudo"

ssh_vm() { ssh -i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
               -o UserKnownHostsFile="$STATE_DIR/known_hosts" -o ConnectTimeout=5 -o BatchMode=yes "sandbox@$VM_IP" "$@"; }
active_profile() { cat "$STATE_DIR/active" 2>/dev/null || true; }
vm_defined() { virsh dominfo "$VM" >/dev/null 2>&1; }
vm_running() { [ "$(virsh domstate "$VM" 2>/dev/null)" = "running" ]; }

load_profile() {
  local f="$HERE/profiles/$1.conf"
  [ -f "$f" ] || die "no profile $f"
  CPUS=3 MEMORY_MB=8192 DISK_GB=40 INTERNET=restricted FRIEND_SSH=off FRIEND_PORTS="" BACKUP_PATHS=""
  # shellcheck source=/dev/null
  . "$f"
  case "$INTERNET" in on|restricted) ;; *) die "INTERNET must be on or restricted";; esac
  case "$FRIEND_SSH" in on|off) ;; *) die "FRIEND_SSH must be on or off";; esac
  for p in $FRIEND_PORTS; do [[ "$p" =~ ^[0-9]{1,5}/(tcp|udp)$ ]] || die "bad port '$p' (use 25565/tcp)"; done
}

ensure_key() {
  if [ ! -f "$KEY" ]; then
    info "creating the server->VM admin key $KEY"
    ssh-keygen -q -t ed25519 -N "" -C "server->sandbox" -f "$KEY"
    chmod 600 "$KEY"
  fi
}

# Host firewall for the sandbox bridge. Separate nft table so the host's own
# rules stay untouched. Our drops run before Docker's and libvirt's accepts.
fw() {
  local mode=${1:-restricted} extra=""
  if [ "$mode" = restricted ]; then
    extra='
    iifname "sbx0" ip daddr { 9.9.9.9, 149.112.112.112 } meta l4proto { tcp, udp } th dport 53 accept
    iifname "sbx0" tcp dport 443 accept
    iifname "sbx0" udp dport { 3478, 41641 } accept
    iifname "sbx0" drop'
  fi
  nft -f - <<EOF
destroy table inet sandbox
table inet sandbox {
  set private4 {
    type ipv4_addr; flags interval;
    elements = { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16,
                 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 }
  }
  # VM -> server: nothing new (replies to the server's own SSH are allowed).
  chain input {
    type filter hook input priority filter - 10; policy accept;
    iifname "$BRIDGE" ct state established,related accept
    iifname "$BRIDGE" drop
  }
  chain forward {
    type filter hook forward priority filter - 10; policy accept;
    # Nothing (LAN, Docker, VPN) may open a connection to the VM; only replies.
    oifname "$BRIDGE" ct state established,related accept
    oifname "$BRIDGE" drop
    # VM -> private ranges (home network, Docker, VPN, NAS): never. IPv6: off.
    iifname "$BRIDGE" ip daddr @private4 drop
    iifname "$BRIDGE" meta nfproto ipv6 drop$extra
  }
}
EOF
  # Docker sets the FORWARD policy to DROP, which would also cut the VM off the
  # internet. Let the sandbox bridge through (our table above already filtered it).
  if iptables -nL DOCKER-USER >/dev/null 2>&1; then
    iptables -C DOCKER-USER -i "$BRIDGE" -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -i "$BRIDGE" -j ACCEPT
    iptables -C DOCKER-USER -o "$BRIDGE" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
      || iptables -I DOCKER-USER -o "$BRIDGE" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  fi
}

ensure_net() {
  # libvirt writes a small state file here even with DHCP off; the folder normally
  # comes with dnsmasq-base, which we don't need.
  install -d -m 0755 /var/lib/libvirt/dnsmasq
  if ! virsh net-info "$NET" >/dev/null 2>&1; then
    virsh net-define "$HERE/sandbox.network.xml" >/dev/null
  fi
  virsh net-autostart "$NET" --disable >/dev/null
  grep -q 'Active:.*yes' <<<"$(virsh net-info "$NET")" || virsh net-start "$NET" >/dev/null
}

make_seed() { # $1 = user-data file, $2 = instance id
  local tmp; tmp=$(mktemp -d)
  sed -e "s|__SANDBOX_PUBKEY__|$(cat "$KEY.pub")|" -e "s|__HOSTNAME__|$VM|" "$1" > "$tmp/user-data"
  printf 'instance-id: %s\nlocal-hostname: %s\n' "$2" "$VM" > "$tmp/meta-data"
  cloud-localds --network-config="$HERE/base/network-config.yaml" "$SEED" "$tmp/user-data" "$tmp/meta-data"
  rm -rf "$tmp"
}

wait_ssh() {
  info "waiting for the VM to answer on SSH (first boot can take a few minutes)"
  for _ in $(seq 1 90); do ssh_vm true 2>/dev/null && return 0; sleep 5; done
  die "VM did not come up on SSH; check: virsh console $VM"
}

push_friend_rules() {
  local tcp="" udp="" p out
  for p in $FRIEND_PORTS; do
    case "$p" in */tcp) tcp="$tcp${tcp:+, }${p%/tcp}";; */udp) udp="$udp${udp:+, }${p%/udp}";; esac
  done
  [ "$FRIEND_SSH" = on ] && tcp="22${tcp:+, }$tcp"
  out="# Written by sandbox.sh for profile $(active_profile). Friends over Tailscale reach only these.\n"
  [ -n "$tcp" ] && out="${out}add element inet guest friend_tcp { $tcp }\n"
  [ -n "$udp" ] && out="${out}add element inet guest friend_udp { $udp }\n"
  printf "%b" "$out" | ssh_vm "sudo tee /etc/nftables.d/friends.nft >/dev/null && sudo systemctl reload nftables"
}

# FRIEND_SSH=on: one shared login "guest" with a random password. It is a normal
# user (no sudo, no Docker), and port 22 is only open over Tailscale. All other
# accounts stay key-only.
make_guest() {
  local pw; pw=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n' | sed 's/..../&-/g; s/-$//')
  # The password goes in over stdin, so it never shows up in a process list.
  printf 'guest:%s\n' "$pw" | ssh_vm 'set -e
    id guest >/dev/null 2>&1 || sudo adduser --quiet --disabled-password --gecos "" guest </dev/null
    printf "Match User guest\n  PasswordAuthentication yes\n" | sudo tee /etc/ssh/sshd_config.d/60-guest.conf >/dev/null
    sudo sshd -t </dev/null
    sudo systemctl reload ssh </dev/null
    sudo chpasswd' >&2 || return 1
  echo "$pw"
}

# Progress of the base build, read from the VM's console log. The steps are real,
# but they don't all take equally long. Stops early if the VM never starts booting.
wait_build() {
  local start=$SECONDS t step=0 text="starting" bar i
  while [ "$(virsh domstate sandbox-base-build)" != "shut off" ]; do
    t=$((SECONDS - start))
    if   seen 'SANDBOX-STEP cleanup';   then step=5 text="cleaning up"
    elif seen 'SANDBOX-STEP tailscale'; then step=4 text="installing Tailscale"
    elif seen 'Setting up ';            then step=3 text="setting up packages"
    elif seen "running 'modules:final'"; then step=2 text="downloading updates and packages"
    elif seen 'Linux version|systemd\[1\]|Cloud-init v'; then step=1 text="booting"
    fi
    bar=""; for i in 1 2 3 4 5 6; do [ "$i" -le "$step" ] && bar="$bar###" || bar="$bar..."; done
    printf '\r  [%s] step %d/6  %02d:%02d  %-34s' "$bar" "$step" $((t / 60)) $((t % 60)) "$text"
    [ "$step" -gt 0 ] || [ "$t" -lt 120 ] || { echo; die "the VM did not start booting within 2 minutes, see $BUILD_LOG"; }
    [ "$t" -lt 1800 ] || { echo; die "not finished after 30 minutes, see $BUILD_LOG"; }
    sleep 2
  done
  t=$((SECONDS - start))
  printf '\r  [##################] step 6/6  %02d:%02d  %-34s\n' $((t / 60)) $((t % 60)) "VM powered off"
  # The VM only prints this after checking that everything is really installed.
  seen 'SANDBOX-BASE-OK' || die "the build ended but something is missing in the VM, see $BUILD_LOG"
}
seen() { grep -qaE "$1" "$BUILD_LOG" 2>/dev/null; }

cmd_build_base() {
  vm_defined && die "a project VM exists; run reset first"
  command -v cloud-localds >/dev/null || die "cloud-image-utils missing (see README)"
  ensure_key
  install -d -m 0711 "$IMG_DIR"; install -d -m 0700 "$STATE_DIR"
  local dl="$IMG_DIR/download" build="$IMG_DIR/base-build.qcow2"
  install -d "$dl"
  info "downloading $DEBIAN_IMG and its checksums from cloud.debian.org"
  curl -fL --retry 3 -o "$dl/$DEBIAN_IMG" "$DEBIAN_URL/$DEBIAN_IMG"
  curl -fsSL -o "$dl/SHA512SUMS" "$DEBIAN_URL/SHA512SUMS"
  (cd "$dl" && grep " $DEBIAN_IMG\$" SHA512SUMS | sha512sum -c -) || die "checksum mismatch"
  cp "$dl/$DEBIAN_IMG" "$build"
  qemu-img resize -q "$build" 10G
  make_seed "$HERE/base/user-data.yaml" "sandbox-base-$(date +%s)"
  fw on; ensure_net
  virsh dominfo sandbox-base-build >/dev/null 2>&1 && { virsh destroy sandbox-base-build >/dev/null 2>&1 || true; virsh undefine sandbox-base-build >/dev/null; }
  rm -f "$BUILD_LOG"
  info "first boot: installing Docker, Tailscale, firewall, updates (VM powers off when done)"
  # --video vga: the Debian 13 image hangs right after GRUB without a graphics card.
  virt-install --name sandbox-base-build --memory 2048 --vcpus 2 --cpu host-passthrough \
    --osinfo linux2022 --import --graphics none --video vga --noautoconsole \
    --disk "path=$build,bus=virtio,discard=unmap" --disk "path=$SEED,device=cdrom" \
    --network "network=$NET,model=virtio,mac=$VM_MAC" --serial "pty,log.file=$BUILD_LOG" --wait 0 >/dev/null
  wait_build
  virsh undefine sandbox-base-build >/dev/null
  info "locking the base image"
  [ -f "$BASE" ] && chmod 0644 "$BASE"
  qemu-img convert -q -O qcow2 -c "$build" "$BASE.new" && mv "$BASE.new" "$BASE"
  chmod 0444 "$BASE"
  rm -rf "$build" "$dl" "$SEED" "$BUILD_LOG"
  fw restricted
  virsh net-destroy "$NET" >/dev/null
  info "base ready: $(du -h "$BASE" | cut -f1)"
}

cmd_new() {
  local profile=${1:?usage: new <profile>}
  [ -f "$BASE" ] || die "no base image yet: run build-base"
  vm_defined && die "project '$(active_profile)' is still there: back it up and run reset first"
  load_profile "$profile"; ensure_key
  info "new project '$profile': ${CPUS} cores, ${MEMORY_MB} MB, ${DISK_GB} GB, internet $INTERNET"
  qemu-img create -q -f qcow2 -F qcow2 -b "$BASE" "$LAYER" "${DISK_GB}G"
  make_seed "$HERE/base/project-user-data.yaml" "sandbox-$profile-$(date +%s)"
  echo "$profile" > "$STATE_DIR/active"; rm -f "$STATE_DIR/known_hosts"
  fw "$INTERNET"; ensure_net
  # cpu shares 25: under load the server's services win; memballoon free page
  # reporting: RAM the guest frees goes back to the server.
  virt-install --name "$VM" --memory "$MEMORY_MB" --vcpus "$CPUS" --cpu host-passthrough \
    --osinfo linux2022 --import --graphics none --video vga --noautoconsole --autostart \
    --disk "path=$LAYER,bus=virtio,discard=unmap" --disk "path=$SEED,device=cdrom" \
    --network "network=$NET,model=virtio,mac=$VM_MAC" \
    --memballoon model=virtio,freePageReporting=on \
    --channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0 \
    --xml ./cputune/shares=25
  virsh autostart "$VM" --disable >/dev/null   # started by sandbox.service after the firewall
  wait_ssh
  if [ -s "$TS_KEY" ]; then
    # In a subshell: if Tailscale fails, the VM itself is still fine.
    (cmd_tailscale) || echo "warning: not connected to Tailscale. Try again with: sudo $0 tailscale"
  fi
  (cmd_friends) || echo "warning: friend access is not set up. Try again with: sudo $0 friends"
  if [ -s "$TS_KEY" ]; then
    cat <<EOF

Project '$profile' is running. Next:
  sudo $0 ssh
EOF
    return 0
  fi
  cat <<EOF

Project '$profile' is running. Next:
  1. sudo $0 ssh
Only if friends need access:
  2. sudo $0 acl   (first: merge this into your Tailscale policy, it defines tag:sandbox)
  3. in the VM: sudo tailscale up --advertise-tags=tag:sandbox --hostname=sandbox-$profile
     (open the printed link and approve; no key is stored anywhere)
  4. Share the machine with your friends in the Tailscale admin console.
EOF
}

cmd_tailscale() {
  local p key; p=$(active_profile); [ -n "$p" ] || die "no active project"
  vm_running || die "the VM is not running"
  [ -s "$TS_KEY" ] || die "$TS_KEY is missing (see README.md)"
  key=$(cat "$TS_KEY")
  # OAuth secrets make short-lived machines by default; this one must survive a stopped VM.
  case "$key" in tskey-client-*) key="$key?ephemeral=false&preauthorized=true" ;; esac
  info "connecting to Tailscale as sandbox-$p"
  # The key goes in over stdin and only touches the VM's memory (/dev/shm), never its disk.
  # shellcheck disable=SC2016
  printf '%s' "$key" | ssh_vm 'f=$(mktemp -p /dev/shm) && trap "rm -f $f" EXIT && cat > "$f" &&
    sudo tailscale up --auth-key="file:$f" --advertise-tags=tag:sandbox --hostname='"'sandbox-$p'"' --timeout=60s' \
    || die "Tailscale login failed (is tag:sandbox in the policy, and the key still valid?)"
  info "connected: sandbox-$p, address $(ssh_vm tailscale ip -4)"
}

cmd_friends() { # can be run again after changing FRIEND_PORTS or FRIEND_SSH; makes a new guest password
  local p ip x pw=""; p=$(active_profile); [ -n "$p" ] || die "no active project"
  vm_running || die "the VM is not running"
  load_profile "$p"
  push_friend_rules
  if [ "$FRIEND_SSH" = on ]; then pw=$(make_guest) || die "could not create the guest login"; fi
  [ -n "$FRIEND_PORTS$pw" ] || { info "friends: no access (nothing opened in the profile)"; return 0; }
  ip=$(ssh_vm tailscale ip -4 2>/dev/null) || ip="<Tailscale address of the VM>"
  echo
  echo "For your friends (and your own PC):"
  echo "  1. Share sandbox-$p: https://login.tailscale.com/admin/machines"
  echo "  2. Address: $ip   open ports: ${FRIEND_PORTS:-none}"
  for x in $FRIEND_PORTS; do [ "$x" != 80/tcp ] || echo "     Browser: http://$ip"; done
  [ -z "$pw" ] || echo "  3. SSH: ssh guest@$ip   password: $pw   (shown only now; run 'friends' again for a new one)"
}

cmd_start() {
  local p; p=$(active_profile); [ -n "$p" ] || die "no active project"
  load_profile "$p"; fw "$INTERNET"; ensure_net
  vm_running || virsh start "$VM" >/dev/null
  info "running ($p)"
}

cmd_stop() { # clean shutdown, hard stop after 2 minutes (also used when the server shuts down)
  vm_running || { echo "not running"; return 0; }
  virsh shutdown "$VM" >/dev/null
  for _ in $(seq 1 60); do vm_running || { info "stopped"; return 0; }; sleep 2; done
  virsh destroy "$VM" >/dev/null; info "did not shut down in time: stopped hard"
}

cmd_boot() { # sandbox.service: bring an active project back after a server reboot
  [ -n "$(active_profile)" ] && vm_defined && cmd_start || true
}

cmd_backup() {
  local p; p=$(active_profile); [ -n "$p" ] || { echo "no active project"; return 0; }
  load_profile "$p"
  [ -n "$BACKUP_PATHS" ] || { echo "profile has no BACKUP_PATHS"; return 0; }
  vm_running || { echo "VM not running, nothing new to save"; return 0; }
  install -d -m 0700 "$BACKUP_DIR"
  local out
  out="$BACKUP_DIR/$p-$(date +%F-%H%M).tar.zst"
  # shellcheck disable=SC2086
  ssh_vm "sudo tar -C / --zstd -cf - $(for d in $BACKUP_PATHS; do printf '%q ' "${d#/}"; done)" > "$out.part"
  mv "$out.part" "$out"
  # keep the 7 newest per project
  ls -1t "$BACKUP_DIR/$p-"*.tar.zst 2>/dev/null | tail -n +8 | xargs -r rm -f
  info "saved $out ($(du -h "$out" | cut -f1))"
}

cmd_reset() {
  local p; p=$(active_profile)
  vm_defined || [ -f "$LAYER" ] || die "nothing to reset"
  echo "This deletes the project VM '${p:-?}' and everything inside it."
  echo "Backups in $BACKUP_DIR are kept. Remove the machine in the Tailscale admin console too."
  read -r -p "Type the project name to confirm: " ans
  [ "$ans" = "$p" ] || die "not confirmed"
  vm_running && virsh destroy "$VM" >/dev/null
  vm_defined && virsh undefine "$VM" >/dev/null
  rm -f "$LAYER" "$SEED" "$STATE_DIR/active" "$STATE_DIR/known_hosts"
  virsh net-destroy "$NET" >/dev/null 2>&1 || true
  info "reset done. Left on the server: the base image ($(du -h "$BASE" 2>/dev/null | cut -f1))"
}

cmd_status() {
  local p names n running
  p=$(active_profile)
  echo "base:    $( [ -f "$BASE" ] && du -h "$BASE" | cut -f1 || echo missing)"
  echo "project: ${p:-none}"
  vm_defined && echo "vm:      $(virsh domstate "$VM")" || echo "vm:      not defined"
  [ -f "$LAYER" ] && echo "layer:   $(du -h "$LAYER" | cut -f1) used"
  ls -1t "$BACKUP_DIR" 2>/dev/null | head -3 | sed 's/^/backup:  /' || true

  # Every VM on this machine, not only ours: there should never be a second one.
  echo
  echo "all VMs on this machine:"
  virsh list --all
  running=$(pgrep -c qemu-system || true)   # counted without libvirt, as a second opinion
  echo "running VM processes: $running"
  names=$(virsh list --all --name)
  for n in $names; do
    [ "$n" = "$VM" ] || echo "WARNING: unexpected VM '$n' (sandbox-base-build is normal only while build-base runs)"
  done
  [ "$running" -le 1 ] || echo "WARNING: $running VMs are running, expected at most 1"
}

cmd_acl() {
  local p; p=$(active_profile); [ -n "$p" ] || die "no active project"
  load_profile "$p"
  cat <<EOF
Tailscale admin console -> Access controls. The sandbox gets its own tag and
NO grant of its own, so it can never open a connection to your other devices.
Make sure your existing rules use autogroup:member (not "*") as source.
Needed once: which ports friends really reach is decided by the firewall in the VM,
from FRIEND_PORTS and FRIEND_SSH of the project (now: ${FRIEND_PORTS:-none}, SSH $FRIEND_SSH).

  "tagOwners": { "tag:sandbox": ["autogroup:admin"] },
  "grants": [
    { "src": ["autogroup:member"], "dst": ["*"], "ip": ["*"] },
    { "src": ["autogroup:shared"], "dst": ["tag:sandbox"], "ip": ["*"] }
  ]
EOF
}

case "${1:-}" in
  build-base) cmd_build_base ;;
  new)        shift; cmd_new "$@" ;;
  start)      cmd_start ;;
  stop)       cmd_stop ;;
  ssh)        shift; export TERM=xterm-256color; ssh_vm "$@" ;;   # the VM doesn't know every terminal type (kitty ...)
  tailscale)  cmd_tailscale ;;
  friends)    cmd_friends ;;
  backup)     cmd_backup ;;
  reset)      cmd_reset ;;
  status)     cmd_status ;;
  acl)        cmd_acl ;;
  boot)       cmd_boot ;;
  fw)         p=$(active_profile); if [ -n "$p" ]; then load_profile "$p"; fw "$INTERNET"; else fw restricted; fi ;;
  *) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
