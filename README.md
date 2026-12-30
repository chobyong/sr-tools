# sr-tools

Scripts for our edge boxes (SRs). No passwords, keys or addresses belong here.

## nic-order-fix.sh

Keeps port names the same after every reboot on boxes with both copper (`igc`)
and 10G fiber (`ixgbe`) ports: copper first from `eth0`, then fiber. It adds
the boot option `rd.driver.pre=igc`.

| Box | What it does |
|---|---|
| No mix of `igc` and `ixgbe` ports | Nothing |
| No bond set up | Adds the option, reboots after 1 minute |
| Bond set up, or it can't tell | Reports only, changes nothing |
| Already fixed | Says so |

### Install

Paste as root on a new box, after the install and before adding the node key.
It runs only if the checksum matches.

```bash
cd /root
C=625798b4ccdbbd827c7f072d7b02180a335f779a
R=https://raw.githubusercontent.com/chobyong/sr-tools
wget -qO nic-order-fix.sh $R/$C/nic-order-fix.sh
H=19ab3016db90f4b78318bab6c1eb1da1b896a9be1209d91e3a0034b5457cdcea
echo "$H  nic-order-fix.sh" | sha256sum -c && bash nic-order-fix.sh
```

After changing the script, update `C` (the commit) and `H` (the checksum) here.

### Details

- `--check` only reports. `--apply` adds the option on any box, without a reboot.
- "No bond set up" means that `/etc/bonding/bonding.conf` has an empty key
  setting and there is no `mtun` or `tun` interface.
- It reboots at most once: with the option active it never reboots again.
- If `update-grub` fails, it puts the boot settings back.

**Undo:** remove `rd.driver.pre=igc` from `/etc/default/grub`, then run
`update-grub`. The original files are in `/root/nic-order-fix.backup`.

**Tests:** `sudo bash tests/run.sh` (simulated boxes; needs `grub-common`).
