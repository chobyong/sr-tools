# sr-tools

Scripts for our edge boxes (SRs). No passwords, keys or addresses belong here.

## nic-order-fix.sh

Keeps port names the same after every reboot on the **N150 box**: copper is
`eth0` to `eth3`, fiber is `eth4` and `eth5`. It adds the boot option
`rd.driver.pre=igc`.

It acts only on that box's ports: 4x Intel I226-V copper and 2x Intel 82599ES
fiber. Other models with copper (`igc`) and fiber (`ixgbe`) ports, such as the
Silicom 80500-0214, can have a different correct order, so it leaves them alone.

| Box | What it does |
|---|---|
| Any other model | Says "NOT COMPATIBLE" and names the model, changes nothing |
| N150, no bond set up | Adds the option, reboots after 1 minute |
| N150, bond set up or it can't tell | Reports only, changes nothing |
| N150, already fixed | Says so |

### Install

Paste as root on a new box, after the install and before adding the node key.
It runs only if the checksum matches.

```bash
cd /root
C=1823bd0efdffebaaddff23daaa8b081456f9e070
R=https://raw.githubusercontent.com/chobyong/sr-tools
wget -qO nic-order-fix.sh $R/$C/nic-order-fix.sh
H=c72e8b989988ca7279f28c058fa884e51733cbffb45c70d359be82124632c19a
echo "$H  nic-order-fix.sh" | sha256sum -c && bash nic-order-fix.sh
```

**Don't use version 1.0** (install lines with `C=625798b...`). It also acts on
other models, where the port order it expects can be wrong.

After changing the script, update `C` (the commit) and `H` (the checksum) here.

### Details

- `--check` only reports. `--apply` adds the option on an N150 even with a
  bond set up, and never reboots.
- "No bond set up" means that `/etc/bonding/bonding.conf` has an empty key
  setting and there is no `mtun` or `tun` interface.
- It reboots at most once: with the option active it never reboots again.
- If `update-grub` fails, it puts the boot settings back.

**Undo:** remove `rd.driver.pre=igc` from `/etc/default/grub`, then run
`update-grub`. The original files are in `/root/nic-order-fix.backup`.

**Tests:** `sudo bash tests/run.sh` (simulated boxes; needs `grub-common`).
