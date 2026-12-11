# Runbook — POCO F8 Pro (`annibale`)

On-device acceptance procedure. `docs/PORT-ANNIBALE.md` explains *why* the build looks the way
it does; this file is only the sequence to run, what to expect, and when to stop.

Nothing here writes to a partition. The stock driver is replaced in RAM only, so **a reboot is
always the rollback**. The bootloader may stay locked and root may stay per-session.

Target baseline: HyperOS 4 `OS4.0.6.0.XPKMIXM`, kernel `6.6.118-android15-8-g0908354dac1b-ab16143355-4k`,
`qca_cld3_kiwi_v2.ko` `5.2.1.119O`. If `uname -a` or the stock module hash disagree, stop — the
artifacts are for a different build and the preflight will refuse anyway.

---

## Preconditions

- Root manager able to `insmod` (KernelSU / SukiSU / Magisk). No boot service is installed, and
  the module is not expected to survive a reboot.
- Wi-Fi **on**, Hotspot **off** (SoftAP and the AWDL monitor vdev are mutually exclusive in this
  firmware family; the bundle refuses to start rather than fight it).
- **Sending needs the station down.** `browse` and every `send` pause Wi-Fi while they run and
  restore it afterwards; that is the difference between a coin flip and 100% on hardware. Turning
  the VPN off as well is what made send reliable in testing.
- **VPNs are handled from 2.0.4**, not forbidden: the mDNS socket is pinned to `awdl0` with
  `SO_BINDTOIFINDEX`, so a default route in a tunnel no longer captures discovery. Before 2.0.4 a
  VPN broke it silently — confirmed on hardware with Tailscale: iPad said "no people found
  nearby", `browse` timed out, yet `tx_acc` climbed and both AWDL peers stayed visible. 2.0.4
  prints a warning when a VPN is up and proceeds; 2.0.3 refused to start.
- A Mac or iPhone to transfer to, plus `adb` on a PC to pull evidence.
- `$MOD` below means `/data/adb/modules/poco-f8-pro-airdrop`. Run everything as root.

## Shorthand

```sh
su
MOD=/data/adb/modules/poco-f8-pro-airdrop
P=/sys/module/qca_cld3_kiwi_v2/parameters
```

---

## Step 0 — capture the baseline *before* touching anything

```sh
adb push scripts/collect_annibale_device_info.sh /data/local/tmp/
adb shell su -c "sh /data/local/tmp/collect_annibale_device_info.sh"
adb pull /sdcard/annibale_collect.tar.gz
```

The script **refuses to run as `shell`**: without root, `dmesg`, `/data/adb` and
`/vendor_dlkm/lib/modules/*.ko` are unreadable and every section comes out empty, which looks like
a device answer when it is really a permission problem. Verify it worked before trusting it:

```sh
tar -xzOf annibale_collect.tar.gz annibale_collect/stock_ko_sha256.txt
# must print a sha256 line, NOT "UNREADABLE"
```

That hash must equal `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd`, the stock
driver the `.ko` was ABI-verified against. If it differs, stop: the vendor partition is not the
build this port was measured on and the module would not match.

This answers the questions that make a later failure diagnosable instead of mysterious: the
HyperOS 4 island protocol setting the app reads (`Settings.System notification_focus_protocol`),
whether `su` survives a killed parent, the region/`hwc` values, and the resident module set.

Read `island/island_protocol.txt` first. If `notification_focus_protocol` is absent or `0`, the app
falls back to a plain notification and the Super Island path cannot be judged on this ROM.

---

## Step 1 — install

Flash `poco-f8-pro-airdrop-magisk-v2.0.8-OS4.0.6.0-k6.6.118.zip` from the root manager
(Modules → Install from storage). This is the supported path on **SukiSU Nova**, which unpacks the
zip and runs `customize.sh` itself — it never executes `META-INF/update-binary`. The zip is also
Magisk-flashable, but the KernelSU layout is what this bundle targets (`/data/adb/ksu/bin` on
`PATH` for the `airdropctl` shim).

Then verify:

```sh
ls /data/adb/modules/poco-f8-pro-airdrop/bin
# airdropctl  airdropd  awdl-snapshot  owly  region_check.sh
sh $MOD/bin/airdropctl preflight
```

Expected: `Preflight OK: device, kernel, stock driver checksum and dependencies all match.`

**Before the first reboot, that directory does not exist yet.** SukiSU stages a freshly flashed
module in `/data/adb/modules_update/poco-f8-pro-airdrop` and only moves it into
`/data/adb/modules/poco-f8-pro-airdrop` on the next boot. This is expected, not a failed install,
and **you do not need to reboot to use AirDrop**: `airdropctl` resolves its own directory, the
`airdropctl` shim and the app both fall back to the staged copy. Either use the staged path

```sh
ls /data/adb/modules_update/poco-f8-pro-airdrop/bin
MOD=/data/adb/modules_update/poco-f8-pro-airdrop
```

or copy it into place once, which also makes the staged copy irrelevant:

```sh
cp -a /data/adb/modules_update/poco-f8-pro-airdrop/. /data/adb/modules/poco-f8-pro-airdrop/
```

The same applies to `owly`: a daemon started from the staged tree keeps running from it, so pick
one path per session instead of mixing them.

`preflight` checks the codename, the kernel version, the stock `.ko` SHA-256, the ten resident
dependencies and the hotspot guard. A failure here means an artifact mismatch, not a driver
problem — stop and re-read the message.

### Fallback: no module manager at all

The bundle does not need to be *installed* to work — `airdropctl` resolves the module directory
from its own path and falls back to `/data/adb/modules/poco-f8-pro-airdrop` only when the tree is
not next to it. So a plain unzip works, and is the path to use when your root is a memory-only
solution with no `ksud`/`magisk` and no `/data/adb`:

```sh
adb push poco-f8-pro-airdrop-magisk-v2.0.8-OS4.0.6.0-k6.6.118.zip /data/local/tmp/
su -c 'mkdir -p /data/local/tmp/airdrop && cd /data/local/tmp/airdrop && unzip -o /data/local/tmp/poco-f8-pro-airdrop-magisk-v2.0.8-OS4.0.6.0-k6.6.118.zip'
su -c 'chmod 0755 /data/local/tmp/airdrop/bin/*'
su -c 'sh /data/local/tmp/airdrop/bin/airdropctl preflight'
```

Then use `MOD=/data/local/tmp/airdrop` for the rest of this document. Configuration lands in
`/data/poco-f8-pro-airdrop` when `/data/adb` is missing, and run state in `/data/local/tmp/awdl`.
Nothing here is persistent: reboot removes it.

Optional but useful for the record:

```sh
sh $MOD/bin/region_check.sh
```

It prints country code, band support, the `awdl_*` parameters and the region/EDCA dmesg lines.

---

## Gate A — the module loads

```sh
sh $MOD/bin/airdropctl load
sh $MOD/bin/airdropctl status
grep qca_cld3_kiwi_v2 /proc/modules
cat $P/awdl_status
```

Expected: `Loaded /data/adb/modules/poco-f8-pro-airdrop/qca_cld3_kiwi_v2-awdl.ko in RAM (stock /vendor untouched)`,
the module present in `/proc/modules`, and `awdl_status` readable.

`load` already handles the ordering: Wi-Fi off → `rmmod` stock → `insmod` patched → Wi-Fi on →
wait for `wlan0`, and **rolls back to stock automatically** if either the insert or `wlan0` fails.

| Symptom | Cause | Action |
|---|---|---|
| `insmod` fails, `err -13` | protected/vendor-only symbol (§11.1) | stop; needs a different symbol set, not a retry |
| `disagrees about version of symbol` | modversion CRC mismatch | stop; the `.ko` is not for this build |
| kCFI trap / panic | CFI type mismatch | reboot; stock Wi-Fi returns |
| `rmmod` fails / busy | something holding the wlan driver | reboot, retry once |
| loads, but no `wlan0` | driver up, datapath not | `airdropctl logs`, then reboot |

Snapshot the evidence:

```sh
sh $MOD/bin/awdl-snapshot
```

---

## Gate B — vdevs come up (the real go/no-go)

This is the gate that decides whether the approach is viable at all (§15.1).

```sh
sh $MOD/bin/airdropctl up send-only
ip -o link show | grep -E 'wlan0|awdl0|awdlndi0|awdlmon0'
cat $P/awdl_status
ping -c 20 -i 0.2 1.1.1.1
sh $MOD/bin/awdl-snapshot
```

Expected: `awdlndi0` (NDI) **and** `awdlmon0` (monitor) exist alongside `wlan0`, `awdl0` (the TAP
`owly` creates) appears, and `wlan0` keeps passing traffic with 0% loss.

**Abort the whole port if** the firmware rejects vdev creation, `awdl_enable` cannot be written,
or `wlan0` dies when the monitor vdev is added. That is not a bug in this patch set — it means the
firmware will not do concurrent AWDL, and the fallback is a different design (AWDL data on the NDI
vdev with a firmware peer), not a config tweak.

---

## Gate C — frames actually transmit

```sh
cat $P/awdl_tx_stats
dmesg | grep -iE 'awdl|dp_mon|kcfi' | tail -n 80
```

Expected: TX completion counters that advance, drops at 0, and no `kcfi`/`BUG`/`arm-smmu` lines.
`awdl_tx_stats` is the counter set the bridge maintains; a flat counter means the bridge worker is
not sending, which is a userspace/CHANNEL problem rather than a firmware one.

Bring the receive path up for the next gate:

```sh
sh $MOD/bin/airdropctl up ask
```

Keep the companion APK open in the foreground — it broadcasts the Apple Continuity AirDrop BLE
advertisement that wakes a sleeping iPhone's AWDL radio. Without it, iOS often never lists the
device.

---

## Gate D — a real transfer

Start **slow and correct**, matching the only configuration ever observed completing a transfer in
this project's field notes (`awdl_phy=0`, `awdl_rate_mbps=6`):

```sh
sh $MOD/bin/airdropctl set-config --speed compatible
sh $MOD/bin/airdropctl status
```

`set-config` re-applies immediately if the radio is up.

1. On the iPhone/Mac, open the share sheet and look for **POCO F8 Pro**.
2. Send a small file first (~100 KB), then a photo, then a short video.
3. Accept. Three equivalent ways since 2.0.8:
   - the **HyperOS island / notification** card (`AirDrop from <name>`), Decline or Accept;
   - the in-app `INCOMING TRANSFER` card;
   - `sh $MOD/bin/airdropctl accept`.
   Or set the mode to **Auto-accept** and skip the tap entirely.
4. Watch the progress bar: it is real bytes from `$DOWNLOAD_DIR/.owly-staging-*`, not a timer, and it
   updates at most once a second. It stops at 99 % until the files are renamed into place.
5. Verify integrity — a completed transfer that is corrupt is a failure:

```sh
sha256sum /sdcard/Download/AirDrop/*
```

In the other direction:

```sh
sh $MOD/bin/airdropctl browse 30      # discovers peers for 30 s
sh $MOD/bin/airdropctl send /sdcard/Download/somefile.jpg
```

Expect this to be **slow**. Correctness is the pass condition; throughput is not. Discovery and
bulk transfer are limited by the monitor-vdev RX path having no Block-Ack session with the peer,
legacy-rate replies, and a userspace data path. Do not read "slow" as "broken".

Only after a transfer verifies, step up and re-measure one variable at a time:

```sh
sh $MOD/bin/airdropctl set-config --speed fast     # HT MCS-4
sh $MOD/bin/airdropctl set-config --speed max      # HT MCS-7, A-MSDU=2
```

If a profile breaks the transfer, go back one step and record it — that is a result, not a
regression.

### Advertising identity (optional, 2.0.8)

The AWDL interface keeps a fixed MAC by default. To re-roll it on every enable — which is what an
Apple device sees on the AWDL/NDI interfaces; the station's own MAC is never touched — either
flip **Random AirDrop address** in the app (the current address is shown under the switch) or:

```sh
sh $MOD/bin/airdropctl set-config --random-mac 1
sh $MOD/bin/airdropctl status | grep -o '"mac":"[^"]*"'   # changes per enable
```

The mDNS instance id does **not** follow the MAC: it is persisted once in
`/data/adb/poco-f8-pro-airdrop/mdns_id`, so the iPad still sees one `POCO F8 Pro (id)` rather than a
new entry per session. Delete that file to mint a new identity (expect one stale entry per Apple
device afterwards). `--mac <addr>` pins an address and turns the option back off.

---

## Gate E — teardown and rollback

```sh
sh $MOD/bin/airdropctl down          # stops receiver + owly, awdl_enable=0, keeps driver
sh $MOD/bin/airdropctl unload        # rmmod patched, reload stock
grep qca_cld3_kiwi_v2 /proc/modules  # stock module back
ip -o link show | grep wlan0
sh $MOD/bin/awdl-snapshot
```

Repeat-cycle check for the MAC-slot leak class of bug (a known failure mode on the sibling port):

```sh
i=0; while [ $i -lt 10 ]; do
  sh $MOD/bin/airdropctl up send-only
  sh $MOD/bin/airdropctl down
  i=$((i+1))
done
dmesg | grep -iE 'mac|vdev' | tail -n 40
```

Expected: every cycle succeeds, no "no free MAC" errors, no leaked `awdlndi0`/`awdlmon0`.
Finally `sh $MOD/bin/airdropctl unload` and confirm stock Wi-Fi is normal again.

If anything is wedged: **reboot**. Nothing was written to a partition.

---

## If `airdropctl` hangs instead of printing

Check these two first, they separate the two causes:

```sh
su -c 'head -5 /data/adb/modules/poco-f8-pro-airdrop/module.prop'                      # works?
su -c 'timeout 3 cat /sys/module/qca_cld3_kiwi_v2/parameters/awdl_status; echo rc=$?'   # works?
```

- **Both answer, but `airdropctl` never returns** — the CLI file itself is damaged, not the
  driver. On 2.0.1 this was a real bug: the `/data/adb/ksu/bin/airdropctl` shim was written
  through a symlink left by 2.0.0, which replaced `bin/airdropctl` with the shim so it exec'd
  itself in a loop. Fixed in **2.0.2**, whose installer also repairs the live copy. Reflash 2.0.2.
- **`rc=124` on the `awdl_status` read** — the driver is wedged in a firmware/monitor teardown.
  Reboot: nothing is written to `/boot`, `/vendor` or `/system`, so a reboot always restores the
  stock driver. Then `airdropctl load` again and send the `dmesg` tail.

## If an incoming Ask never appears (and the sender says "declined")

Two causes, both fixed in **2.0.9**, and one of them applies to any version you flashed without
rebooting:

```sh
su -c 'head -1 /data/local/tmp/awdl/airdropd.log'      # started ... version=?
su -c 'grep -o "module_version[^,]*" /data/local/tmp/awdl/state.json'
```

- **The daemon is older than the module.** `airdropd` runs forever and `start_daemon` used to leave
  a live pid alone, so a reflash on a booted phone kept the previous daemon — with the previous
  behaviour — until reboot. 2.0.9 restarts it when `bin/airdropd` changes. On an older module:
  `su -c 'kill $(cat /data/local/tmp/awdl/airdropd.pid)'`, then toggle AirDrop to start the installed
  one.
- **You missed the 15 s window.** Before `0011`, `owly` declined an offer nobody answered within 15 s,
  while the island card stayed up for 120 s. 2.0.9 raises the window to 120 s and, if it expires,
  clears the card, broadcasts `declined` and logs `expired unanswered`.

So: the card appears within a second of the iPad offering, and you have two minutes. If neither
happens, send `su -c 'tail -40 /data/local/tmp/awdl/receive.log'` and the daemon log — the offer
block and the `accept? [y/N]` prompt are both in there.

## Upgrade test — 2.0.1 → 2.0.2 (do this once, in order)

2.0.1 shipped a broken installer: it wrote the `/data/adb/ksu/bin/airdropctl` shim through a
symlink left by 2.0.0, overwriting `bin/airdropctl` with the shim so every command exec'd itself
and hung. 2.0.2 fixes the installer, makes the shim refuse to exec itself, and **repairs the
damaged copy in place**, so this upgrade needs no reboot.

**1. Flash 2.0.2** and watch for `- Repaired the live airdropctl` in the install log.

**2. The CLI answers again** (this is the whole point of the upgrade):

```sh
MOD=/data/adb/modules/poco-f8-pro-airdrop
su -c "ls -l /data/adb/ksu/bin/airdropctl"        # regular file, not a symlink
su -c "$MOD/bin/airdropctl status"                # JSON within a second, not a hang
```

**3. Driver and radio still load** (Gate A regression):

```sh
su -c "$MOD/bin/airdropctl preflight"             # Preflight OK: ...
su -c "$MOD/bin/airdropctl load"                  # Loaded ... in RAM
su -c "$MOD/bin/airdropctl up ask"                # discoverable:true, mon=awdlmon0
```

Wi-Fi drops and restores during `load`; that is expected.

**4. The new fix — the mDNS instance no longer changes.** This is what 2.0.2 actually adds:

```sh
grep 'receiving as' /data/local/tmp/awdl/receive.log        # note the id in (....)
su -c "$MOD/bin/airdropctl down"
su -c "$MOD/bin/airdropctl up ask"
grep 'receiving as' /data/local/tmp/awdl/receive.log
```

Both lines must show the **same** id, and it should be the interface MAC in hex
(`0217f2600002`). On 2.0.1 it was random per start, which is what left a second
"POCO F8 Pro" on Apple devices.

**5. One entry on the iPad.** Toggle the iPad's Wi-Fi off/on once to flush records left by
earlier restarts, then look at AirDrop: exactly one `POCO F8 Pro`.

**6. Transfer still works** — have the iPad send a small file and confirm it lands in
`/sdcard/Download/AirDrop/`. This is the regression check for the `owly` swap; the kernel module
is byte-identical to 2.0.0/2.0.1 (`f41b49e1…`), so anything broken here is `owly`.

Finish with `su -c "$MOD/bin/awdl-snapshot"` and keep the tarball.

## What to send back

After each gate, run `sh $MOD/bin/awdl-snapshot` and keep the tarball. Together with the Step 0
`annibale_collect.tar.gz`, that is enough to diagnose without a second session:

- `env.txt` — identity, module set, SELinux, taint
- `params.txt` — every live `awdl_*` value (what the profile actually applied)
- `interfaces.txt` — vdev presence, addresses, `ip -d link` flags
- `dmesg_awdl.txt` — driver/firmware rejection reasons
- `state.txt` + `log_*.log` — what `airdropctl` decided and why

## Pass criteria

| Gate | Pass |
|---|---|
| A | module in `/proc/modules`, `awdl_status` readable, `wlan0` returns |
| B | `awdlndi0` + `awdlmon0` + `awdl0` exist, `wlan0` unaffected |
| C | `awdl_tx_stats` advances, no drops, no kCFI/BUG |
| D | iPhone→phone and phone→Mac complete and SHA-256 matches |
| E | 10 cycles clean, `unload` returns the stock driver |

A + B is the minimum bar for calling the port a release candidate. D is the bar for calling it
working.
