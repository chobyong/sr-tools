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

1. Finish the normal software install on the new box. **Don't add the node key
   yet.**
2. Log in as root, on the console port if you can, because addresses can change
   at the reboot.
3. Paste this whole block. It runs only if the checksum matches.

```bash
cd /root
C=1823bd0efdffebaaddff23daaa8b081456f9e070
R=https://raw.githubusercontent.com/chobyong/sr-tools
wget -qO nic-order-fix.sh $R/$C/nic-order-fix.sh
H=c72e8b989988ca7279f28c058fa884e51733cbffb45c70d359be82124632c19a
echo "$H  nic-order-fix.sh" | sha256sum -c && bash nic-order-fix.sh
```

4. Read the last lines of the output:

| Message | What to do |
|---|---|
| `REBOOTING in 1 minute` | Wait for the reboot, then do step 5 |
| `OK: already fixed` | Nothing, continue with step 6 |
| `NOT COMPATIBLE` | Nothing. The fix isn't for this model |
| `REPORT ONLY` | A bond is set up, or it can't tell. Nothing was changed. Check the legs first, then use `--apply` |
| `NOT rebooting` | The fix is in. Reboot when it suits you |
| `STOP: ...` | Don't reboot. Read the reason |
| `nic-order-fix.sh: FAILED` | The download failed or the file changed. Nothing ran |

5. After the reboot, check it. This changes nothing:

```bash
bash /root/nic-order-fix.sh --check
```

   It should say `OK: already fixed, and the names are right.`

6. Add the node key and set up the bond: copper is `eth0` to `eth3`, fiber is
   `eth4` and `eth5`.

To only look at a box first, add ` --check` to the end of the block's last line.

### Versions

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
