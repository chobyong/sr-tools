#!/bin/bash
# Copper ports (igc) first, then fiber ports (ixgbe), on the N150 box only.
# Adds the boot option rd.driver.pre=igc. Safe to run again.
# Any other model is left alone, because its right port order can differ.
#
#   nic-order-fix.sh           no bond set up: fix it, reboot in 1 minute
#                              bond set up or unsure: report, change nothing
#   nic-order-fix.sh --check   report only
#   nic-order-fix.sh --apply   fix it even with a bond set up, never reboot
#
# Exit: 0 = nothing left to do, or the fix is in and a reboot is scheduled
#       1 = stopped on a problem     2 = needs a person (see the output)
VERSION=1.2
OPT=rd.driver.pre=igc
GRUB=/etc/default/grub
CFG=/boot/grub/grub.cfg
CONF=/etc/bonding/bonding.conf

say()  { echo "$*"; }
stop() { say "STOP: $*"; exit 1; }

MODE=auto
case "${1:-}" in
  "") ;;
  --check) MODE=check ;;
  --apply) MODE=apply ;;
  *) stop "unknown option $1 (use --check or --apply)" ;;
esac
[ $# -le 1 ] || stop "use one option at a time"
[ "$(id -u)" = 0 ] || stop "run this as root"
say "nic-order-fix $VERSION on $(uname -n)"

# --- Does this box need it? ------------------------------------------------
# One line per physical ethN port: driver-rank, PCI address, name, driver
PORTS=$(for d in /sys/class/net/eth*; do
  [ -e "$d/device/driver" ] || continue
  drv=$(basename "$(readlink -f "$d/device/driver")")
  case $drv in igc) r=1 ;; ixgbe) r=2 ;; *) r=9 ;; esac
  echo "$r $(basename "$(readlink -f "$d/device")") $(basename "$d") $drv"
done | sort)

# The only layout this is proven on: 4x I226-V copper + 2x 82599ES fiber
N150="4 igc 0x8086:0x125c, 2 ixgbe 0x8086:0x10fb"
MODEL=$(while read -r _ _ name drv; do
  [ -n "$name" ] || continue
  dev=/sys/class/net/$name/device
  echo "$drv $(cat "$dev/vendor"):$(cat "$dev/device")"
done <<<"$PORTS" | sort | uniq -c | awk '{printf "%s%s %s %s", s, $1, $2, $3; s=", "}')
if [ "$MODEL" != "$N150" ]; then
  hw=$(cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | xargs -d '\n')
  cpu=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | xargs)
  say "NOT COMPATIBLE: this script is only for the N150 box."
  say "This model: ${hw:-unknown}"
  say "CPU: ${cpu:-unknown}"
  say "Ports: ${MODEL:-none named ethN}"
  say "The fix did not run. Nothing was changed."
  if grep -qs "$OPT" /proc/cmdline "$GRUB" "$CFG"; then
    say "WARNING: $OPT is set on this box, but it isn't proven here."
    say "Have it reviewed before the next reboot."
    exit 2
  fi
  exit 0
fi
grep -qsE '^Name=eth' /etc/systemd/network/*.link \
  && stop "port names are already set in /etc/systemd/network"
grep -qsE '[^A-Z]NAME="?eth' /etc/udev/rules.d/*.rules \
  && stop "port names are already set in /etc/udev/rules.d"

# Expected names: copper in PCI order from eth0, then fiber in PCI order
RIGHT=yes; n=0
say "Port names:"
while read -r _ _ name drv; do
  note=""
  [ "$name" = "eth$n" ] || { RIGHT=no; note="  -> becomes eth$n"; }
  kind=copper; [ "$drv" = ixgbe ] && kind=fiber
  say "  $name $(cat "/sys/class/net/$name/address") $kind$note"
  n=$((n + 1))
done <<<"$PORTS"

# --- Is a bond set up? Never print this file: it holds the node key --------
# STATE: none = safe to reboot, set = in use, unsure = treated as in use
STATE=unsure; NODEKEY="not found in $CONF"
if [ -r "$CONF" ] && grep -qi 'key' "$CONF"; then
  if grep -vE '^[[:space:]]*([#;]|$)' "$CONF" \
     | grep -qiE "key[\"']?[=:[:space:]]+[\"']?[^=:[:space:]\"']"; then
    STATE="set"; NODEKEY=yes
  else
    STATE=none; NODEKEY=empty
  fi
fi
TUN=$(for d in /sys/class/net/mtun* /sys/class/net/tun[0-9]*; do
  [ -e "$d" ] && basename "$d"
done | xargs)
[ -z "$TUN" ] || STATE="set"
say "Bond set up: $STATE (node key: $NODEKEY, tunnels: ${TUN:-none})"

has_opt() { grep -qE "(^|[[:space:]\"'])$OPT([[:space:]\"']|\$)"; }
ACTIVE=no; has_opt </proc/cmdline && ACTIVE=yes
SAVED=no
grep '^GRUB_CMDLINE_LINUX=' "$GRUB" 2>/dev/null | has_opt && SAVED=yes
LINUX='^[[:space:]]*linux[^[:space:]]*[[:space:]]+[^[:space:]]*vmlinuz'
boot_lines_ok() {
  ALL=$(grep -cE "$LINUX" "$CFG" 2>/dev/null)
  WITH=$(grep -E "$LINUX" "$CFG" 2>/dev/null | grep -cE "[[:space:]]$OPT([[:space:]]|\$)")
  [ "${ALL:-0}" -gt 0 ] && [ "$ALL" = "$WITH" ]
}
INCFG=no; boot_lines_ok && INCFG=yes

if [ $ACTIVE = yes ] && [ $RIGHT = no ]; then
  stop "the option is active but the names are still wrong. Rebooting won't help."
fi
if [ $ACTIVE = yes ] && [ $SAVED = yes ] && [ $INCFG = yes ]; then
  say "OK: already fixed, and the names are right."
  exit 0
fi

show_uses() {
  local u
  u=$(grep -snoE 'eth[0-9]+' /etc/network/interfaces /etc/network/interfaces.d/* \
      "$CONF" | sort -u -t: -k1,1 -k3,3)
  [ -z "$u" ] || { say "Settings on this box that use port names:"; sed 's/^/  /' <<<"$u"; }
  say "Also check the legs in the Manager."
}

if [ $MODE = check ] || { [ $MODE = auto ] && [ $STATE != none ]; }; then
  say "REPORT ONLY: nothing was changed."
  if [ $SAVED = yes ] || [ $INCFG = yes ]; then
    say "The option is already saved, so the next reboot can use it."
  fi
  [ $RIGHT = yes ] || say "The names above will change after the fix and a reboot."
  show_uses
  say "To apply without a reboot: bash $0 --apply"
  exit 2
fi

# --- Apply -----------------------------------------------------------------
command -v dracut >/dev/null || stop "this box does not use dracut"
command -v lsinitrd >/dev/null || stop "lsinitrd is missing"
[ -f "$GRUB" ] || stop "$GRUB is missing"
FOUND=0
for k in /boot/vmlinuz-*; do
  [ -e "$k" ] || continue
  v=${k#/boot/vmlinuz-}; FOUND=1
  lsinitrd "/boot/initrd.img-$v" 2>/dev/null | grep '/igc\.ko' >/dev/null \
    || stop "the igc driver is not in the boot image for $v"
done
[ $FOUND = 1 ] || stop "no kernel found in /boot"

BAK=/root/nic-order-fix.backup
mkdir -p "$BAK" || stop "can't create $BAK"
[ -e "$BAK/grub" ] || cp -a "$GRUB" "$BAK/grub" || stop "backup failed"
[ -e "$BAK/grub.cfg" ] || cp -a "$CFG" "$BAK/grub.cfg" || stop "backup failed"
# What to go back to if this run fails
OLD=$(mktemp -d) || stop "can't create a temporary folder"
trap 'rm -rf "$OLD"' EXIT
cp -a "$GRUB" "$OLD/grub" && cp -a "$CFG" "$OLD/grub.cfg" || stop "backup failed"
undo() {
  cat "$OLD/grub" >"$GRUB" && cat "$OLD/grub.cfg" >"$CFG" \
    || stop "$*. UNDO FAILED: don't reboot. Backups are in $BAK"
  stop "$*. The boot settings were put back."
}

if [ $SAVED = no ]; then
  if grep -q '^GRUB_CMDLINE_LINUX=' "$GRUB"; then
    sed -i -E "/^GRUB_CMDLINE_LINUX=/{
      s/^(GRUB_CMDLINE_LINUX=)\"([^\"]*)\"/\1\"\2 $OPT\"/;t
      s/^(GRUB_CMDLINE_LINUX=)'([^']*)'/\1'\2 $OPT'/;t
      s/^(GRUB_CMDLINE_LINUX=)([^[:space:]\"']*)[[:space:]]*\$/\1\"\2 $OPT\"/
    }" "$GRUB"
  else
    echo "GRUB_CMDLINE_LINUX=\"$OPT\"" >>"$GRUB"
  fi
  grep '^GRUB_CMDLINE_LINUX=' "$GRUB" | has_opt || undo "could not edit $GRUB"
fi
update-grub >"$OLD/log" 2>&1 || { cat "$OLD/log"; undo "update-grub failed"; }
boot_lines_ok || undo "the option is in $WITH of $ALL boot lines"
sync
say "FIXED: the option is in all $ALL boot lines. Backup: $BAK"

if [ $ACTIVE = yes ]; then
  say "OK: the names are already right. No reboot needed."
  exit 0
fi
if [ $MODE = apply ] || [ $STATE != none ]; then
  say "NOT rebooting. It takes effect at the next reboot."
  show_uses
  exit 2
fi
if pgrep -x 'apt|apt-get|dpkg|unattended-upgr' >/dev/null; then
  say "NOT rebooting: software is being installed. Reboot when it ends."
  exit 2
fi
shutdown -r +1 "Port name fix" >/dev/null 2>&1 \
  || { say "Could not schedule the reboot. Run: reboot"; exit 2; }
say "REBOOTING in 1 minute. To cancel: shutdown -c"
say "After it, run this script again. It should say: already fixed"
exit 0
