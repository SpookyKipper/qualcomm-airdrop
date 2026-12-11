# qualcomm-airdrop - native AirDrop on the POCO F8 Pro (`annibale`)

**Apple AirDrop (AWDL) implemented natively on a rooted POCO F8 Pro - stock Wi-Fi firmware, zero `/boot` or `/vendor` modifications, SELinux Enforcing.**

This repository ports [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) - the Motorola Razr 60 Ultra implementation - to the POCO F8 Pro, whose Wi-Fi stack differs (`qca_cld3_kiwi_v2` instead of `peach_v2`) and whose bootloader is locked, so everything runs from RAM for the duration of a session.
Xiaomi optimizations from [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) were also used. 


- **Xiaomi 15 (`dada`)** → [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop)
- **Motorola Razr 60 Ultra (`leap_geuw`)** → [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) 

---

## Device and tested environment

- **Model** - POCO F8 Pro `annibale`, `2510DPC44G`
- **SoC / Wi-Fi** - SM8750 / `qca_cld3_kiwi_v2` `5.2.1.119O` ( `kiwi` is target type `31`, distinct from `peach`'s `37`)
- **OS / kernel** - HyperOS 4 / Android 17 `OS4.0.6.0.XPKMIXM`, kernel `6.6.118-android15-8-g0908354dac1b-ab16143355-4k`
- **Bootloader / root** - locked, verified-boot green; temporary root only (SukiSU / KernelSU family)
- **Root** - SukiSU Nova + [`shark-en 2.5.25`](https://github.com/kpgc10kai/Shark-en) + SELinux enforced
- **Status** - **works on hardware**: a real iPad → phone transfer was received and verified, and a phone → iPad send completed; see [`docs/PORT-ANNIBALE.md`](docs/PORT-ANNIBALE.md) §18
- **Integrity** - Play integrity all pass
- ✅️ Working

Procedure on a fresh device: [`docs/RUNBOOK-ANNIBALE.md`](docs/RUNBOOK-ANNIBALE.md). Porting notes and field evidence: [`docs/PORT-ANNIBALE.md`](docs/PORT-ANNIBALE.md).

---

## Port Highlights

- **Different Wi-Fi module, same generation.** `annibale` runs `qca_cld3_kiwi_v2.ko`, not `peach_v2`. The AWDL mechanism is shared with upstream, but the module name, sysfs path (`/sys/module/qca_cld3_kiwi_v2/parameters/awdl_*`), stock `.ko` hash and dependency set all differ - separate patches, separate build, separate bundle. The two upstreams are both peach_v2.
- **Locked bootloader, per-session root.** The tested device ships `flash.locked=1` / `verifiedbootstate=green` and only ever holds temporary root, so there is **no boot service** and no `LOAD_AT_BOOT`: the stock driver stays in place until you start AirDrop after gaining root, and a reboot is always the rollback. Nothing is written to `/vendor`, `/vendor_dlkm`, `/boot` or `/system`, so Play Integrity boot state is untouched.
- **Reproducible source pins.** Build from `MiCode/vendor_qcom_opensource_wlan` `annibale-w-oss` `55250c0` and `MiCode/Xiaomi_Kernel_OpenSource` `annibale-w-oss` `f66f8c8`. `Module.symvers` is assembled from the device's own `boot_a.img` kallsyms plus the shipped vendor `.ko`, and the build stops unless all **569** stock modversion CRCs resolve.
- **HyperOS Hyper Island.** Incoming offers appear as an island card with Decline/Accept and are answerable for 120 s; auto-accept mode goes straight to transfer. Cards, progress and cancel are the same components as upstream, driven by `airdropd`.
- **Opt-in random MAC.** Random mac address on AWDL every time AirDrop is turned on as an option 
- **Companion app.** Start/stop, Ask vs Auto, speed profile, channel, random MAC, history and the control-center tile. Its version is read from `module.prop`, so the installed app reports the same package version the module manager shows.

---

## Install

> The prebuilt `qca_cld3_kiwi_v2-awdl.ko` is ABI-matched to `OS4.0.6.0.XPKMIXM` + kernel `6.6.118`. `airdropctl` re-verifies the stock driver SHA-256 before swapping and refuses to load if your ROM or kernel differs.

1. Flash `poco-f8-pro-airdrop-magisk-v2.0.9-OS4.0.6.0-k6.6.118.zip` in **SukiSU / KernelSU** (or Magisk) and install the bundled companion APK.
   **Tested under SukiSU Nova only**
3. Gain root - the module installs no boot hooks, so nothing is loaded yet.
4. Start AirDrop from the app, the **control-center tile**, or the CLI:

```sh
su -c "airdropctl preflight"        # device, kernel, stock .ko hash, deps, hotspot guard
su -c "airdropctl test-stock-cycle" # optional: prove rmmod/insmod of the stock driver is safe
su -c "airdropctl load"             # swap in the patched driver (RAM only)
su -c "airdropctl up ask"           # discoverable, ask before accepting
su -c "airdropctl status"
su -c "airdropctl browse 10"        # find peers (pauses Wi-Fi, restores it after)
su -c "airdropctl send --to 'iPad' /sdcard/Download/photo.jpg"
su -c "airdropctl accept"           # answer a pending offer from the CLI
su -c "airdropctl cancel-send"      # or cancel-receive
su -c "airdropctl down"             # stop advertising, keep the driver loaded
su -c "airdropctl unload"           # back to the stock driver, no reboot
```

Reboot at any time for a 100% stock Wi-Fi stack.

**First time on this device, follow [`docs/RUNBOOK-ANNIBALE.md`](docs/RUNBOOK-ANNIBALE.md)** instead of the short form above: it runs the gates in order (module loads → vdevs up → frames transmit → real transfer → rollback), starts from the `compatible` speed profile rather than the shipped `max` default, and captures evidence at each step with `awdl-snapshot`.

---

## How It Works

```
┌────────────────────────────────────────────────────────────────────────────┐
│  Android App  : HyperOS Super Island + BLE Continuity wake + QS Tile +     │
│                 Share Sheet + Live↔Motion Photo + Transfer History         │
├────────────────────────────────────────────────────────────────────────────┤
│  owly + airdropd/ctl : AWDL TAP (awdl0) + mDNS + HTTPS/TLS server :8771    │
├────────────────────────────────────────────────────────────────────────────┤
│  RAM-only qcacld-3.0 patches : awdlndi0 + awdlmon0 + raw TX bypass         │
│                                + HW RX MAC filter (WMI ACK)                │
├────────────────────────────────────────────────────────────────────────────┤
│  Stock Qualcomm Wi-Fi FW (unmodified) : wlan0 DBS stays connected          │
└────────────────────────────────────────────────────────────────────────────┘
```

Kernel side, the whole port is three patches:

- [`patches/annibale/0001-qcacld-3.0-kiwi-concurrent-awdl.patch`](patches/annibale/0001-qcacld-3.0-kiwi-concurrent-awdl.patch) - concurrent NDI + monitor vdevs, raw `00:17:f2` Action and `0x0088` QoS Data TX bypass, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` hardware ACK filter, `awdl_*` sysfs tunables.
- [`patches/annibale/0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch`](patches/annibale/0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch) - monitor-mode coexistence for `kiwi` (`TARGET_TYPE_KIWI` = 31), keeping `CONFIG_NO_RX_PKT_HDR_TLV`.
- [`patches/annibale/0003-qcacld-3.0-kiwi-global-edca-params.patch`](patches/annibale/0003-qcacld-3.0-kiwi-global-edca-params.patch) - forces EDCA parameters on. Load-bearing here: this device's INI ships `gEnableEdcaParams=1`, which the unpatched driver drops on a non-CN SKU.

Userspace is `omdrop-owl` plus [`patches/0003`–`0011`](patches/), applied by `scripts/build/build_owly.sh`: static musl build, Android FUSE `renameat2` fallback, `owly standalone`, periodic mDNS re-announce, upload watchdog, stable mDNS instance, `SO_BINDTOIFINDEX` pinning to the AWDL interface, and a 120 s ask window.

---

## Build from Source

```sh
python3 scripts/build/annibale_symvers.py   # 569-symbol gate -> stock-artifacts/annibale/Module.symvers
scripts/build/build_annibale_ko.sh          # baseline + AWDL .ko, ABI-verified against 13 checks
scripts/build/build_owly.sh                 # static aarch64-musl owly, patches 0003..0011
cd android-app && ./gradlew assembleRelease
BUILD_OUT=../../build-out scripts/build/package_annibale_bundle.sh   # zip + SHA256SUMS.txt + companion APK
```

`scripts/build/annibale_symvers.py` is the gate that matters: it must print `569 0 0` (stock modversions, missing, CRC mismatches) before any compile.

Both artifacts are built in CI, and neither is committed:

- `.github/workflows/kernel-module.yml` - symvers gate (asserted byte-identical to the committed table), clang `r510928` toolchain, static `owly`, baseline + AWDL `.ko` through the 13-check ABI gate, companion APK pulled from the app workflow, bundle assembled and re-verified inside the archive. Artifact: `annibale-kernel-module`.
- `.github/workflows/android-app.yml` - `assembleDebug` + `assembleRelease`, then a **v3.2 hybrid re-sign** (ECDSA P-384 + ML-DSA-65 in one block, with a v3.0 block underneath for older devices). Artifact: `airdrop-apk`. Recipe and verification: [`docs/SIGNING.md`](docs/SIGNING.md).

The release APK is not byte-reproducible (signatures are randomised), so identify a build by its ABI receipt plus `(commit, patch set)` rather than by hash.

### 2-Minute Gate 0 Quickstart (porting to another Qualcomm phone)

Before compiling anything for a new device, verify over `adb` (root) that your phone runs `qcacld-3.0` and supports raw AWDL frames:

```sh
./scripts/gate0/razr_recon.sh
adb push scripts/gate0/nl80211_safe_probe.py /data/local/tmp/
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --mode list"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode action --freqs 5220,5745,2437 --count 10"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode data   --freqs 5220,5745,2437 --count 10"'
```

See [`docs/NOTES.md`](docs/NOTES.md) and [`docs/AWDL-SPEC.md`](docs/AWDL-SPEC.md) for field notes and ABI porting guidance.

---

## Known Limitations

- **Fixed-channel discovery latency.** Announcements go out on one configured channel (6 / 44 / 149) instead of hopping the peer's AWDL channel sequence, so first discovery can take a few seconds. Channel 6 is fixed in the app; 44 and 149 remain available in the CLI and config, because 5GHz channels do not seem to work reliably.
- **No SoftAP alongside AWDL.** A hotspot and the AWDL monitor vdev cannot share the radio; the preflight guard refuses to start in that state.
- **VPNs.** From 2.0.4 the mDNS socket is pinned to the AWDL interface (`SO_BINDTOIFINDEX`), so a default-route VPN such as Tailscale no longer silently steals discovery. If a peer still fails to appear with a VPN up, turn it off - some setups install advisory rules that override the pin. The app shows that hint when a VPN is detected and `airdropctl status` reports `"vpn"`. However, VPN being up still interferes most of the time and it is recommended to have it OFF during transfer (send/receive).
- **Kernel/ROM coupling.** `qca_cld3_kiwi_v2-awdl.ko` is an out-of-tree module, so it must be rebuilt after a ROM or kernel OTA. The preflight hash gate will refuse to load a mismatched build rather than risk the Wi-Fi stack.
- **No boot-time AirDrop.** Root is assumed per-session, so the receiver cannot be armed automatically after a reboot.
- **Throughput** POCO -> iDevice can be tuned and pretty fast, iDevice -> POCO is slow. 2MB file takes ~10-20 seconds
- **WiFi coexistence** POCO -> iDevice automatically turns wifi off, no matter 2.4/5GHz for the most reliable AirDrop device search. iDevice -> POCO can have wifi connected though. 

---

## Credits & License

- Upstream implementation for the Motorola Razr 60 Ultra: **[`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)** (MIT).
- AWDL / AirDrop userspace built on **[`t4t5/omdrop-owl`](https://github.com/t4t5/omdrop-owl)** (MIT) and the **[`seemoo-lab/owl`](https://github.com/seemoo-lab/owl)** / [Open Wireless Link](https://owlink.org/) research (SEEMOO, TU Darmstadt).
- Kernel patches modify Qualcomm `qcacld-3.0` / `qca-wifi-host-cmn` (GPL-2.0 / ISC dual-licensed source).
- Xiaomi optimizations from [`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop) 
- **License:** original scripts, module and Android app here are **MIT**; kernel patches are **GPL-2.0**, matching the files they modify.
- Apple, AirDrop and AWDL are trademarks of Apple Inc. Independent interoperability project, unaffiliated with Apple, Qualcomm or Xiaomi.
