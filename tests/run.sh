#!/bin/bash
# Runs nic-order-fix.sh, unmodified, against simulated boxes.
# Needs root, unshare and grub-common. All mounts are private to each case.
# Real: grub-mkconfig, sed, grep. Stand-ins: dracut, lsinitrd, shutdown, pgrep,
# grub-probe, and the files under /sys, /proc/cmdline, /boot and /etc.
SCRIPT=$(readlink -f "$(dirname "$0")/../nic-order-fix.sh")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p /etc/bonding /etc/network /etc/systemd/network /etc/udev/rules.d
PASS=0; FAIL=0
KEY=FAKE-TEST-KEY

box() { # name, then settings as VAR=value
  B=$T/$1; shift
  local order=good cmd=no grub=dq conf=empty tun= drivers= ids= slots= hw="OEM N150" igcimg=yes ug=real apt=no link=no
  [ $# -gt 0 ] && local "$@"
  mkdir -p "$B"/{net,boot/grub,default,network,bonding,root,bin,drv/igc,drv/ixgbe,drv/igb,dev,link}
  local names="eth0 eth1 eth2 eth3 eth4 eth5"
  [ $order = bad ] && names="eth0 eth1 eth2 eth4 eth3 eth5"
  local pci=(02:00.0 03:00.0 04:00.0 05:00.0 01:00.0 01:00.1) i=0 n
  local id=(125c 125c 125c 125c 10fb 10fb); [ -n "$ids" ] && read -ra id <<<"$ids"
  if [ -n "$slots" ]; then read -ra pci <<<"$slots"; names="eth0 eth1 eth2 eth3 eth4 eth5 eth6 eth7"; fi
  local d=(igc igc igc igc ixgbe ixgbe); [ -n "$drivers" ] && read -ra d <<<"$drivers"
  for n in $names; do
    mkdir -p "$B/net/$n" "$B/dev/0000:${pci[i]}"
    echo "00:00:00:00:00:0$i" >"$B/net/$n/address"
    ln -s "/mnt/box/dev/0000:${pci[i]}" "$B/net/$n/device"
    echo 0x8086 >"$B/dev/0000:${pci[i]}/vendor"; echo "0x${id[i]}" >"$B/dev/0000:${pci[i]}/device"
    ln -s "/mnt/box/drv/${d[i]}" "$B/dev/0000:${pci[i]}/driver"
    i=$((i+1))
  done
  mkdir "$B/dmi"; echo "${hw% *}" >"$B/dmi/sys_vendor"; echo "${hw##* }" >"$B/dmi/product_name"
  printf 'processor : 0\nmodel name\t: Test CPU for %s\n' "$hw" >"$B/cpuinfo"
  for n in $tun; do mkdir "$B/net/$n"; done
  local c="ro net.ifnames=0 quiet"; [ $cmd = yes ] && c="$c rd.driver.pre=igc"
  echo "$c" >"$B/cmdline"
  { echo 'GRUB_DEFAULT=0'; echo 'GRUB_DISTRIBUTOR=Debian'
    case $grub in
      dq) echo 'GRUB_CMDLINE_LINUX="net.ifnames=0 quiet console=ttyS0,115200n8"' ;;
      sq) echo "GRUB_CMDLINE_LINUX='net.ifnames=0'  # note" ;;
      bare) echo 'GRUB_CMDLINE_LINUX=quiet' ;;
      none) ;;
      done) echo 'GRUB_CMDLINE_LINUX="quiet rd.driver.pre=igc"' ;;
    esac
    echo 'GRUB_CMDLINE_LINUX_DEFAULT="splash"'; } >"$B/default/grub"
  for n in vmlinuz initrd.img config; do echo x >"$B/boot/$n-6.1.0-42-amd64"; done
  case $conf in
    empty) printf '[node]\n# node key from the Manager\nkey =\n' ;;
    set) printf '[node]\nkey = %s\n' $KEY ;;
    quoted) printf 'node_key: "%s"\n' $KEY ;;
    odd) printf '[node]\nserver = x\n' ;;
  esac >"$B/bonding/bonding.conf"
  [ $conf = missing ] && rm "$B/bonding/bonding.conf"
  echo 'iface eth4 inet dhcp' >"$B/network/interfaces"
  [ $link = yes ] && printf '[Link]\nName=eth5\n' >"$B/link/10-x.link"
  stub() { printf '#!/bin/bash\n%s\n' "$2" >"$B/bin/$1"; chmod +x "$B/bin/$1"; }
  stub dracut :
  stub ksort 'sort -rV'
  stub lsinitrd "[ $igcimg = yes ] && echo 'x/igc.ko.xz'; echo x/ixgbe.ko"
  stub shutdown 'echo "$*" >>/mnt/box/rebooted'
  stub pgrep "[ $apt = yes ]"
  stub grub-probe 'case "$*" in *fs_uuid*) echo 1234;; *target=fs*) echo ext2;; *target=device*) echo /dev/sda4;; *) echo;; esac'
  case $ug in
    fail) stub update-grub 'echo garbage >/boot/grub/grub.cfg; echo boom; exit 1' ;;
    ignores) stub update-grub 'printf "\tlinux /boot/vmlinuz-6 quiet\n" >/boot/grub/grub.cfg' ;;
  esac
  go update-grub >"$B/ug.log" 2>&1
  [ $ug = real ] && { grep -q vmlinuz "$B/boot/grub/grub.cfg" || { echo "HARNESS: no real grub.cfg"; tail -3 "$B/ug.log"; }; }
  cp "$B/default/grub" "$B/orig.grub"; cp "$B/boot/grub/grub.cfg" "$B/orig.cfg"
}
go() {
  unshare -m bash -c '
    B=$1; shift; mkdir -p /mnt/box; mount --bind "$B" /mnt/box
    mount --bind "$B/net" /sys/class/net; mount --bind "$B/cmdline" /proc/cmdline
    mount --bind "$B/cpuinfo" /proc/cpuinfo
    [ -d /sys/class/dmi/id ] && mount --bind "$B/dmi" /sys/class/dmi/id
    mount --bind "$B/boot" /boot; mount --bind "$B/default" /etc/default
    mount --bind "$B/network" /etc/network; mount --bind "$B/bonding" /etc/bonding
    mount --bind "$B/link" /etc/systemd/network; mount --bind "$B/root" /root
    # Ubuntu only: its kernel sorter needs a Python module that may be missing
    [ -e /usr/lib/grub/grub-sort-version ] && mount --bind "$B/bin/ksort" /usr/lib/grub/grub-sort-version
    export PATH=/mnt/box/bin:$PATH; "$@"' _ "$B" "$@"
}
t() { # label, expected exit, expected text, reboot yes/no, changed yes/no, [args]
  local label=$1 rc=$2 text=$3 rb=$4 ch=$5 r=no c=no out got; shift 5
  rm -f "$B/rebooted"
  out=$(go bash "$SCRIPT" "$@" 2>&1); got=$?
  [ -e "$B/rebooted" ] && r=yes
  cmp -s "$B/default/grub" "$B/orig.grub" && cmp -s "$B/boot/grub/grub.cfg" "$B/orig.cfg" || c=yes
  if [ $got = "$rc" ] && grep -qF -- "$text" <<<"$out" && [ $r = "$rb" ] && [ $c = "$ch" ] \
     && ! grep -q "$KEY" <<<"$out"; then
    PASS=$((PASS+1)); echo "ok    $label"
  else
    FAIL=$((FAIL+1)); echo "FAIL  $label (exit $got, reboot $r, changed $c)"; sed 's/^/      /' <<<"$out"
  fi
  OUT=$out
}
box new order=bad;            t "new box, wrong names: fix and reboot" 0 REBOOTING yes yes
[ "$(grep -c 'console=ttyS0,115200n8 rd.driver.pre=igc"' "$B/default/grub")" = 1 ] || { echo "FAIL  old options kept"; FAIL=$((FAIL+1)); }
[ -n "$SHOW" ] && { echo "$OUT"; grep -E 'linux.*vmlinuz' "$B/boot/grub/grub.cfg"; }
cp "$B/default/grub" "$B/orig.grub"; cp "$B/boot/grub/grub.cfg" "$B/orig.cfg"
t "same box again before reboot: no second edit" 0 REBOOTING yes no
box after cmd=yes grub=done;  t "after the reboot: nothing to do" 0 "already fixed" no no
box newok;                    t "new box, names right by luck: fix and reboot" 0 REBOOTING yes yes
box sq grub=sq;               t "single-quoted grub setting" 0 REBOOTING yes yes
box bare grub=bare;           t "unquoted grub setting" 0 REBOOTING yes yes
box none grub=none;           t "no grub setting" 0 REBOOTING yes yes
box live order=bad conf=set tun="mtun0 tun547"; t "live bond: report only" 2 "REPORT ONLY" no no
[ -n "$SHOW" ] && echo "$OUT"
t "live bond, --check" 2 "REPORT ONLY" no no --check
t "live bond, --apply: fix, no reboot" 2 "NOT rebooting" no yes --apply
box q conf=quoted;            t "node key set, tunnels down: report only" 2 "node key: yes" no no
box m tun=mtun0;              t "no key but mtun0 is up: report only" 2 "tunnels: mtun0" no no
box odd conf=odd;             t "config without a key setting: unsure, report only" 2 unsure no no
box miss conf=missing;        t "no bonding.conf: unsure, report only" 2 unsure no no
box chk order=bad;            t "new box, --check: report only" 2 "REPORT ONLY" no no --check
box cu drivers="igc igc igc igc igc igc"; t "copper only: not touched" 0 "NOT COMPATIBLE" no no
box igb drivers="igb igb igb igb ixgbe ixgbe"; t "other copper type: not touched" 0 "NOT COMPATIBLE" no no
box mix drivers="igb igc igc igc ixgbe ixgbe"; t "untested mix: not touched" 0 "NOT COMPATIBLE" no no
# Silicom 80500-0214-G03-SL01x: port order and slots from a real box, IDs assumed
S=(drivers="igc igc igc igc ixgbe ixgbe ixgbe ixgbe" ids="15f3 15f3 15f3 15f3 15c4 15c4 15e4 15e4"
   slots="04:00.0 05:00.0 06:00.0 07:00.0 03:00.0 03:00.1 02:00.0 02:00.1" hw="Silicom 80500-0214-G03-SL01x")
box sil "${S[@]}";            t "Silicom, no bond: not touched" 0 "NOT COMPATIBLE" no no
[ -n "$SHOW" ] && echo "$OUT"
[ ! -d /sys/class/dmi/id ] || grep -q "This model: Silicom 80500-0214-G03-SL01x" <<<"$OUT" || { echo "FAIL  model named"; FAIL=$((FAIL+1)); }
t "Silicom, --check: not touched" 0 "NOT COMPATIBLE" no no --check
t "Silicom, --apply: not touched" 0 "NOT COMPATIBLE" no no --apply
box sil2 "${S[@]}" conf=set tun="mtun0 tun9"; t "Silicom, live bond: not touched" 0 "NOT COMPATIBLE" no no
box sil3 "${S[@]}" grub=done; t "Silicom with the option set by 1.0: warn" 2 "WARNING" no no
box x553 ids="125c 125c 125c 125c 15c4 15c4"; t "N150 layout, other fiber chip: not touched" 0 "NOT COMPATIBLE" no no
box lnk link=yes;             t "names pinned by a .link file: stop" 1 "already set" no no
box loop order=bad cmd=yes grub=done; t "option active, names wrong: stop, no reboot loop" 1 "Rebooting won't help" no no
box img igcimg=no;            t "igc not in boot image: stop" 1 "not in the boot image" no no
box ugf ug=fail;              t "update-grub fails: put back" 1 "were put back" no no
box ugi ug=ignores;           t "update-grub ignores the option: put back" 1 "were put back" no no
box apt apt=yes;              t "software installing: no reboot" 2 "being installed" no yes
box arg;                      t "bad option" 1 "unknown option" no no --foo
echo "$PASS passed, $FAIL failed"; [ $FAIL = 0 ]
