#!/bin/bash
# Runs port-name-check.sh with simulated ports and a stand-in journalctl.
SCRIPT=$(readlink -f "$(dirname "$0")/../port-name-check.sh")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; F=0
mkdir -p "$T/bin" "$T/j"
cat >"$T/bin/journalctl" <<'X'
#!/bin/bash
if [ "$1" = --list-boots ]; then ls "$J" | sort -n | sed 's/$/ id date/'; exit; fi
cat "$J/$3"
X
chmod +x "$T/bin/journalctl"
ports() { # "driver@pci" for eth0, eth1, ...
  rm -rf "$T/net" "$T/d"; mkdir -p "$T/net"; local i=0 p
  for p in "$@"; do
    mkdir -p "$T/net/eth$i" "$T/d/0000:${p#*@}" "$T/d/${p%@*}"
    ln -s "$T/d/0000:${p#*@}" "$T/net/eth$i/device"
    ln -s "$T/d/${p%@*}" "$T/d/0000:${p#*@}/driver"; echo up >"$T/net/eth$i/operstate"; i=$((i+1))
  done
}
boot() { local b=$1 e; shift; for e in "$@"; do echo "${e%%=*} 0000:${e#*=}: NIC Link is Up"; done | sed -E 's/^(.*) (0000:[^=]*)=(eth[0-9]+):/\1 \2 \3:/' >"$T/j/$b"; }
t() { local out; out=$(J=$T/j S=$T/net PATH=$T/bin:$PATH bash "$SCRIPT" 2>&1)
  if grep -qF -- "$2" <<<"$out"; then echo "ok    $1"; else echo "FAIL  $1"; echo "$out"; F=1; fi; }
ports igc@02:00.0 igc@03:00.0 ixgbe@01:00.0
boot -1 igc=03:00.0=eth1 ixgbe=01:00.0=eth2; boot 0 igc=03:00.0=eth1 ixgbe=01:00.0=eth2
t "same names in 2 boots" "No name change found in the last 2 boots"
t "two drivers, nothing fixed" "AT RISK"
boot -1 igc=03:00.0=eth2 ixgbe=01:00.0=eth1
t "swapped names found" "YES: these ports"; t "swapped port listed" "0000:03:00.0: eth1 eth2"
rm "$T/j/-1"; t "one boot only: can't tell" "CAN'T TELL"
ports igc@02:00.0 ixgbe@01:00.0 igc@03:00.0; t "drivers mixed in the order" "SAME ISSUE LIKELY"
ports igc@02:00.0 igc@03:00.0; t "one driver" "One network driver only"
exit $F
