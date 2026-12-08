# qualcomm-airdrop (Xiaomi 15 `dada` + POCO F8 Pro `annibale` Ports)

**Native Apple AirDrop (AWDL) on rooted Qualcomm Android phones — stock Wi-Fi firmware, zero `/boot` or `/vendor` modifications, SELinux Enforcing, regular Wi-Fi stays connected.**

This fork extends [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) with two hardened HyperOS ports — **Xiaomi 15 (`dada`)** and **POCO F8 Pro (`annibale`)** — both featuring **HyperOS Super Island**, **bidirectional Apple Live Photo ↔ Xiaomi Motion Photo conversion (with audio)**, **Transfer History**, and **Mi Share-style transfer cancellation**.

![iPhone discovering Xiaomi 15 over native AirDrop](docs/assets/xiaomi15-airdrop-demo.jpg)

---

## Supported Devices

| Device | SoC / Wi-Fi Chip | OS / Kernel | Status | Notes |
|---|---|---|---|---|
| **POCO F8 Pro** (`annibale`, model `2510DPC44G`) | SM8750 / `qca_cld3_kiwi_v2` (`5.2.1.119O`; chip model not confirmed on-device — `kiwi` target type `31`, distinct from `peach`'s `37`) | HyperOS 4 / Android 17 (`OS4.0.6.0.XPKMIXM`, `6.6.118`) | ✅ Working — real iPad→phone AirDrop transfer verified | Locked bootloader + per-session root: no boot service, `airdropctl load` after gaining root. Receiving is validated; sending, teardown cycles and throughput still need their gates, see [§18.15](docs/PORT-ANNIBALE.md). Procedure: [`docs/RUNBOOK-ANNIBALE.md`](docs/RUNBOOK-ANNIBALE.md) |
| **Xiaomi 15** (`dada`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.119O`) | HyperOS 3 (`xiaomi.eu OS3.0.307.0.WOCCNXM`, `6.6.118`) | ✅ Working | [Prebuilt v1.9.0 release](../../releases) — HyperOS Super Island, Live↔Motion Photos, Cancel |
| **Motorola Razr 60 Ultra** (`leap_geuw`) | SM8750 / WCN7851 (`peach_v2`, `5.2.1.114E`) | Android 15 (`6.6.46`) | ✅ Working | Upstream [`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) (`v1.0.0`) |
| *Your Qualcomm phone* | *WCN6855 / WCN7850 / WCN7851 (`qcacld-3.0`)* | *Android 13–16* | 🧪 Untested | Run Gate 0 below & adapt patches |

---

## Xiaomi 15 (`dada`) Highlights

- **Hardened RAM-only kernel swap:** Loads `qca_cld3_peach_v2-awdl.ko` strictly in RAM from `/data/adb/modules/xiaomi15-airdrop/` with strict preflight verification (device, kernel, stock `.ko` SHA-256, required modules, SoftAP check), opt-in boot loading, boot-loop guard, and automatic rollback to the stock Xiaomi driver on failure.
- **Native HyperOS Super Island (`miui.focus.param` v3):** Live Accept/Decline prompts, real-time transfer progress rings, and a **Mi Share-style circular progress-ring `X` cancel button** for both sending and receiving.
- **Bidirectional Live Photo ↔ Motion Photo (with audio):**
  - **iPhone / iPad → Xiaomi 15:** The app-side conversion is complete — full `.pvt` Live Photo bundles, QuickTime `lpcm` audio transcoded to AAC LC, HEVC B-frames preserved, saved as Xiaomi Gallery-compatible `MVIMG_*.jpg` Motion Photos. **Caveat:** the receiver advertises `flags 0x89` (`RECEIVER_FLAGS`), not the Live Photo bits (`0x3f9` / `SupportsIris` / `SupportsAssetBundle`), because no patch in this tree sets them — so an Apple device will send a still rather than a bundle until that is implemented (see [`docs/PORT-ANNIBALE.md`](docs/PORT-ANNIBALE.md) §18.16).
  - **Xiaomi 15 → iPhone / iPad:** Splits `MVIMG_*.jpg` Motion Photos into `.pvt` bundles with Apple `MakerNote` UUIDs, QuickTime `.MOV` (`mebx` `still-image-time` + native Apple QuickTime v2 `lpcm` audio), and `metadata.plist` — with both a global Settings toggle and a per-share **Send as Live Photo** checkbox.
- **Transfer History & Active Cancel:** Persistent history screen with thumbnails (via MediaStore ownership handoff, no broad storage permissions), open/folder actions, and a one-tap Cancel button on in-flight transfers.
- **Live Speed Profiles:** Switch between `max` (HT MCS7 65 Mbps + A-MSDU), `fast` (HT MCS4 39 Mbps + A-MSDU), and `compatible` (OFDM 6 Mbps) on the fly.

See [`CHANGELOG.md`](CHANGELOG.md) for the full `v1.1.0` → `v2.0.0` revision history.

---

## POCO F8 Pro (`annibale`) Highlights

- **Different Wi-Fi module, same generation:** `annibale` runs `qca_cld3_kiwi_v2.ko` (`5.2.1.119O`), not `peach_v2`. The AWDL mechanism is shared, but the module name, sysfs path (`/sys/module/qca_cld3_kiwi_v2/parameters/awdl_*`), stock `.ko` hash and dependency set all differ - so it is a separate build and a separate bundle.
- **Locked bootloader, per-session root:** the device ships `flash.locked=1` / `verifiedbootstate=green` and only ever has temporary root. There is **no boot service**: the stock driver stays in place until you start AirDrop after gaining root, and a reboot is always the rollback. Nothing is written to `/vendor`, `/vendor_dlkm`, `/boot` or `/system`, so Play Integrity boot state is unaffected.
- **Reproducible source pins:** build from `MiCode/vendor_qcom_opensource_wlan` `annibale-w-oss` `55250c0` and `MiCode/Xiaomi_Kernel_OpenSource` `annibale-w-oss` `f66f8c8`; `Module.symvers` is assembled from the device's own `boot_a.img` kallsyms plus the shipped vendor `.ko`, and gated on all **569** stock modversion CRCs before compiling.
- **Same app, same island, same cancel UX:** the companion app, HyperOS Super Island cards, Transfer History, control-center tile and Live↔Motion Photo conversion are shared with the `dada` port. The only app-side differences are the module path (`/data/adb/modules/poco-f8-pro-airdrop`) and the default AirDrop name (device model).

---

## Install (Xiaomi 15 `dada` — `xiaomi.eu OS3.0.307.0.WOCCNXM`, Kernel `6.6.118`)

> **Important:** The prebuilt `qca_cld3_peach_v2-awdl.ko` is ABI-matched specifically to `xiaomi.eu OS3.0.307.0.WOCCNXM` + kernel `6.6.118`. `airdropctl` verifies the stock driver SHA-256 before swapping and will refuse to load if your ROM/kernel differs.

1. Download `xiaomi15-dada-airdrop-v1.9.0-OS3.0.307.0-k6.6.118.zip` (and optionally `xiaomi15-airdrop-v1.9.0.apk`) from [Releases](../../releases) and verify `SHA256SUMS.txt`.
2. Flash the zip in **KernelSU** or **Magisk** and reboot.
3. Install the companion APK (also bundled inside the module zip), grant **Superuser**, **Notifications**, and **Nearby Devices** permissions.
4. *(Optional, for Super Island)* Ensure Focus Notifications / Super Island is allowed for the app if restricted by HyperOS region rules.
5. Add the **AirDrop** Quick Settings tile (*Off*, *Ask*, *Auto-accept*, *Send only*), or control via root CLI:

```sh
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl status"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl set-mode ask"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl set-config --channel 6 --speed max"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl browse 10"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl send --to 'iPhone' /sdcard/Download/photo.jpg"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl cancel-send"
su -c "/data/adb/modules/xiaomi15-airdrop/bin/airdropctl cancel-receive"
```

---

## How It Works

```
┌──────────────────────────────────────────────────────────────────────────┐
│  Android App  : HyperOS Super Island + BLE Continuity wake + QS Tile +   │
│                 Share Sheet + Live↔Motion Photo + Transfer History       │
├──────────────────────────────────────────────────────────────────────────┤
│  owly + airdropd/ctl : AWDL TAP (awdl0) + mDNS + HTTPS/TLS server :8771  │
├──────────────────────────────────────────────────────────────────────────┤
│  RAM-only qcacld-3.0 patches : awdlndi0 + awdlmon0 + raw TX bypass       │
│                                + HW RX MAC filter (WMI ACK)              │
├──────────────────────────────────────────────────────────────────────────┤
│  Stock Qualcomm Wi-Fi FW (unmodified) : wlan0 DBS stays connected        │
└──────────────────────────────────────────────────────────────────────────┘
```

Inspect the patches directly:
- [`patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch`](patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch) — concurrent NDI + monitor vdevs, raw `00:17:f2` Action + `0x0088` QoS Data TX bypass, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` HW ACK filter, and `awdl_*` sysfs tunables.
- [`patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch`](patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch) — monitor-mode coexistence on Xiaomi 15 `peach_v2` (`5.2.1.119O`).
- [`patches/0003`–`0008`](patches/) — `omdrop-owl` static musl build, Android FUSE `renameat2` fallback, `owly standalone`, periodic mDNS re-announce, upload watchdog, TSV live progress, and Apple Live Photo (`0x3f9` / `.pvt`) support.

---

## Install (POCO F8 Pro `annibale` - `OS4.0.6.0.XPKMIXM`, Kernel `6.6.118`)

> The prebuilt `qca_cld3_kiwi_v2-awdl.ko` is ABI-matched to `OS4.0.6.0.XPKMIXM` + kernel `6.6.118`. `airdropctl` re-verifies the stock driver SHA-256 before swapping and refuses to load if your ROM differs.

1. Flash `poco-f8-pro-airdrop-magisk-v2.0.2-OS4.0.6.0-k6.6.118.zip` in **SukiSU / KernelSU** (or Magisk) and install the bundled companion APK.
2. Gain root (the module installs no boot hooks, so nothing is loaded yet).
3. Start AirDrop from the app, the **control-center tile**, or the CLI:

```sh
su -c "airdropctl preflight"        # device, kernel, stock .ko hash, deps, hotspot guard
su -c "airdropctl test-stock-cycle" # optional: prove rmmod/insmod of the stock driver is safe
su -c "airdropctl load"             # swap in the patched driver (RAM only)
su -c "airdropctl start ask"        # discoverable, Ask before accepting
su -c "airdropctl status"
su -c "airdropctl unload"           # back to the stock driver without rebooting
```

Everything else (`set-config`, `browse`, `send`, `cancel-send`, `cancel-receive`) behaves exactly as on the `dada` port. Reboot at any time for a 100% stock Wi-Fi stack.

**First time on this device, follow [`docs/RUNBOOK-ANNIBALE.md`](docs/RUNBOOK-ANNIBALE.md)** rather than the short form above: it runs the gates in order (module loads → vdevs up → frames transmit → real transfer → rollback), starts from the `compatible` speed profile instead of the shipped `max` default, and captures evidence at each step with `awdl-snapshot`.

---

## Build from Source (Xiaomi 15 `dada`)

```sh
scripts/build/build_dada_ko.sh          # builds & ABI-verifies qca_cld3_peach_v2-awdl.ko
scripts/build/build_dada_userspace.sh   # patches omdrop-owl (0003..0008) & builds static aarch64-musl owly
cd android-app && ./gradlew assembleRelease
scripts/build/package_dada_magisk.sh    # assembles Magisk/KernelSU zip + SHA256SUMS.txt
```

## Build from Source (POCO F8 Pro `annibale`)

```sh
python3 scripts/build/annibale_symvers.py   # 569-symbol gate -> stock-artifacts/annibale/Module.symvers
scripts/build/build_annibale_ko.sh          # baseline + AWDL .ko, ABI-verified against 13 checks
scripts/build/build_dada_userspace.sh       # same owly userspace (patches 0003..0008), static aarch64-musl
cd android-app && ./gradlew assembleRelease
BUILD_OUT=../../build-out scripts/build/package_annibale_bundle.sh   # zip + SHA256SUMS.txt + companion APK
```

`scripts/build/annibale_symvers.py` is the gate that matters: it must print `569 0 0` (stock modversions, missing, CRC mismatches) before any compile.

The companion APK is also built in CI: `.github/workflows/android-app.yml` runs `assembleDebug` + `assembleRelease` on JDK 17 / platform 35 / build-tools 35.0.0 for every change under `android-app/`, verifies the APK with `aapt2`/`apksigner`, prints SHA-256 sums in the job summary and uploads the APKs as the `airdrop-apk` artifact (including a copy named `poco-f8-pro-airdrop.apk` for the bundler). See [`docs/PORT-ANNIBALE.md`](docs/PORT-ANNIBALE.md) for the handoff and its new `§18` for the field notes from this port.

### 2-Minute Gate 0 Quickstart (Porting to Another Qualcomm Phone)

Before compiling anything for a new device, verify over `adb` (root) that your phone runs `qcacld-3.0` and supports raw AWDL frames:

```sh
./scripts/gate0/razr_recon.sh
adb push scripts/gate0/nl80211_safe_probe.py /data/local/tmp/
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --mode list"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode action --freqs 5220,5745,2437 --count 10"'
adb shell 'su -c "python3 /data/local/tmp/nl80211_safe_probe.py --iface wlan0 --mode data   --freqs 5220,5745,2437 --count 10"'
```

See [`docs/NOTES.md`](docs/NOTES.md) and [`docs/AWDL-SPEC.md`](docs/AWDL-SPEC.md) for deep field notes and ABI porting guidance.

---

## Known Limitations

- **Fixed-channel discovery latency:** Announces on a single configured channel (Ch 6 / 44 / 149) rather than dynamically hopping the peer's AWDL channel sequence, so initial discovery can take a few seconds.
- **No simultaneous SoftAP hotspot:** WCN7851 cannot run SoftAP and the AWDL monitor vdev concurrently.
- **VPNs:** from 2.0.4 the mDNS socket is pinned to the AWDL interface (`SO_BINDTOIFINDEX`), so a default-route VPN such as Tailscale or WireGuard no longer steals discovery. Before that it did, silently: AWDL peer frames still arrived (they are handled below the IP stack) while mDNS was routed into the tunnel. If a peer still fails to appear with a VPN on, turn the VPN off — some setups install advisory rules that override the pin. The app shows that hint whenever a VPN is detected, and `airdropctl status` reports `"vpn"` so scripts can check it.
- **Kernel/ROM coupling:** Because `qca_cld3_peach_v2-awdl.ko` / `qca_cld3_kiwi_v2-awdl.ko` are out-of-tree kernel modules, they must be rebuilt after ROM or kernel OTA updates.
- **POCO F8 Pro only:** the monitor-vdev coexistence patch accepts the `PEACH` and `KIWI` target types; other WCN7851 devices need their own target-type entry (see `patches/annibale/0002`).
- **No boot-time AirDrop on `annibale`:** root is per-session, so the receiver cannot be armed automatically after a reboot.

---

## Credits & License

- Original Qualcomm SM8750/WCN7851 port and upstream repository: **[`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop)** (MIT).
- AWDL / AirDrop userspace built on **[`t4t5/omdrop-owl`](https://github.com/t4t5/omdrop-owl)** (MIT) and the **[`seemoo-lab/owl`](https://github.com/seemoo-lab/owl)** / [Open Wireless Link](https://owlink.org/) research (SEEMOO, TU Darmstadt).
- Kernel patches modify Qualcomm `qcacld-3.0` / `qca-wifi-host-cmn` (GPL-2.0 / ISC dual-licensed source).
- **License:** Original scripts, Magisk module, and Android app in this repo are **MIT**; kernel patches are **GPL-2.0** matching the files they modify.
- Apple, AirDrop, and AWDL are trademarks of Apple Inc. Independent interoperability project, unaffiliated with Apple, Qualcomm, Motorola, or Xiaomi.
