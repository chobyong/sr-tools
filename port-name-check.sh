#!/bin/bash
# Do ethN port names change between boots? Read-only, for any model.
VERSION=1.0
[ "$(id -u)" = 0 ] || { echo "STOP: run this as root"; exit 1; }
S=${S:-/sys/class/net}
H=$(mktemp); trap 'rm -f "$H"' EXIT
echo "port-name-check $VERSION"
echo "Box: $(hostname)  up since $(uptime -s)"
cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | paste -sd' '
echo "== Ports now"
SEQ=""
for d in $(ls -d "$S"/eth* 2>/dev/null | sort -V); do
  [ -e "$d/device" ] || continue
  drv=$(basename "$(readlink -f "$d/device/driver")")
  pci=$(basename "$(readlink -f "$d/device")")
  echo "$(basename "$d") $pci $drv $(cat "$d/operstate")"
  SEQ="$SEQ $drv"
done
KINDS=$(echo $SEQ | tr ' ' '\n' | sort -u | grep -c .)
RUNS=$(echo $SEQ | tr ' ' '\n' | uniq | grep -c .)
echo "== Names in earlier boots (up to 10)"
BOOTS=$(journalctl --list-boots --no-pager 2>/dev/null | awk '$1 ~ /^-?[0-9]+$/{print $1}' | tail -10)
N=0
for b in $BOOTS; do
  M=$(journalctl -k -b "$b" --no-pager -o cat 2>/dev/null | grep -v renamed \
    | sed -nE 's/^[a-z0-9_]+ ([0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9])[: ].*\b(eth[0-9]+)\b.*/\1 \2/p' | sort -u)
  [ -n "$M" ] || continue
  N=$((N+1)); echo "$M" >> "$H"
  echo "boot $b: $(echo "$M" | awk '{sub(/^0000:/,"",$1); printf "%s=%s ",$2,$1}')" | fold -s -w 76
done
CHANGED=$(sort -u "$H" | awk '{n[$1]++; v[$1]=v[$1]" "$2} END{for(p in n) if(n[p]>1) print p":"v[p]}' | sort)
PIN=$(ls /etc/systemd/network/*.link /etc/udev/rules.d/*net* 2>/dev/null)
OPT=$(grep -o 'rd.driver.pre=[^ ]*' /proc/cmdline)
echo "== Result"
echo "Boots with port records: $N"
echo "Fixed-name files: ${PIN:-none}   Boot option: ${OPT:-none}"
if [ -n "$CHANGED" ]; then
  echo "YES: these ports had different names in different boots:"
  echo "$CHANGED"
elif [ "$N" -lt 2 ]; then
  echo "CAN'T TELL: fewer than 2 boots in the saved logs to compare."
else
  echo "No name change found in the last $N boots."
fi
if [ "$RUNS" -gt "$KINDS" ]; then
  echo "SAME ISSUE LIKELY: the drivers are mixed in the port order now."
elif [ "$KINDS" -gt 1 ] && [ -z "$PIN$OPT" ]; then
  echo "AT RISK: $KINDS network drivers and nothing fixes the names."
elif [ "$KINDS" -le 1 ]; then
  echo "One network driver only, so this is not the copper/fiber driver issue."
fi
echo "Nothing was changed."
