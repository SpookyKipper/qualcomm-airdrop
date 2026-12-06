# Changelog

All notable changes for the **Xiaomi 15 (`dada`)** and **POCO F8 Pro (`annibale`)** ports of `qualcomm-airdrop` are documented here.
Upstream `v1.0.0` (`Th0rgal/qualcomm-airdrop`) provides the original Motorola Razr 60 Ultra SM8750/WCN7851 implementation.

---

## [Unreleased] — annibale: reproducible CI build, pinned `owly`, on-device runbook
- **Validated on real hardware (§18.15):** an iPad (`Kipper iPad`, `72:31:04:21:af:72`) sent a 356 KB photo to the phone over AWDL and it arrived intact in `/sdcard/Download/AirDrop` — discovery, the `awdl0` TAP and port 8770 all exercised, with `tx_drop=0` across ~4400 frames. This also clears the one silent risk in §11.3 (`rx_pkt_tlv_size`), because the file has to reassemble through the monitor path to arrive at all. Receiving is verified; sending, Gate E teardown and throughput are still open.
- **Works while the module is still staged:** SukiSU keeps a freshly flashed module in `/data/adb/modules_update/poco-f8-pro-airdrop` until the next reboot, so the canonical path has no `bin/` yet and the first install looked broken. The app now probes the staged path too, and `customize.sh` installs a **dispatching shim** at `/data/adb/ksu/bin/airdropctl` instead of a symlink that dangled to a file that did not exist — no reboot is needed before the first AirDrop session.
- **CI kernel pipeline (`.github/workflows/kernel-module.yml`):** the whole chain now runs on a stock `ubuntu-latest` runner — symvers gate (asserted byte-identical to the committed table), clang-r510928 and build-tools fetch, static `aarch64` `owly` from source, baseline + AWDL `.ko` with the 13-check ABI gate, companion APK pulled from the app workflow, bundle assembled and re-verified inside the archive. Publishes nothing; a **draft** release only on dispatch with `create_draft_release`.
- **Six build-path bugs fixed, all previously hidden by a warm local tree:** `BISON_PKGDATADIR` extracted one level too high; the MCA Kconfig shim was written to `src/vendor` although the symlink resolves five levels up to `$WORK_DIR/vendor`; `tools/lib/bpf/Makefile` pins `-Werror` with `override` and broke the `resolve_btfids` host tool; gitiles `503`s were not retried; `actions/cache` never saved the 1.5 GB toolchain because early failures skip the post step; and `APK_PATH` lost its `work/` segment, so a green run shipped a bundle **without the companion APK** (now asserted).
- **`owly` pinned** to `omdrop-owl` `9d4b0fe23ba0625922eb500115093a0d738da749` with `patches/0003`–`0006`, and built from source here as well as in CI. It is not bit-reproducible across hosts (Rust embeds paths and toolchain versions), so provenance is the commit + patch set, not the hash.
- **`bin/awdl-snapshot`:** read-only on-device state snapshot (live `awdl_*` parameters, vdev state, filtered dmesg, `airdropctl` state/logs, `config.env` with the MAC redacted) written to `/sdcard`. Ships in the bundle at `0755` and is covered by `SHA256SUMS.txt` and the installer's checksum pass.
- **`docs/RUNBOOK-ANNIBALE.md`:** the acceptance procedure — baseline capture, install, then gates A (module loads) → B (vdevs up) → C (frames transmit) → D (real transfer) → E (teardown/rollback), with expected output, failure signatures and abort criteria. Gate D deliberately starts from `--speed compatible`, the only profile observed completing a transfer, instead of the shipped `max` default.
- **Vermagic finding documented (§18.7):** the stock module ships `6.6.57-android15-8-4k` while the live kernel is `6.6.118-…-4k`, on `dada` too, so Xiaomi builds vendor modules against a stale GKI tree and the loader is not enforcing it. Both ports correctly target the live string; vermagic is therefore not a substitute for the symvers CRC gate.
- **README accuracy:** `annibale`'s Wi-Fi chip is no longer asserted to be `WCN7851` (never established on-device; `kiwi` is target type `31`, distinct from `peach`'s `37`).

## [v2.0.0] - POCO F8 Pro (`annibale`) Port
- **New device, new Wi-Fi module:** ported the whole stack to the POCO F8 Pro (`annibale`, model `2510DPC44G`, HyperOS 4 / Android 17 `OS4.0.6.0.XPKMIXM`, kernel `6.6.118`), which ships `qca_cld3_kiwi_v2.ko` (`5.2.1.119O`) instead of `peach_v2`. Build output: `qca_cld3_kiwi_v2-baseline.ko` and `qca_cld3_kiwi_v2-awdl.ko`.
- **`Module.symvers` from the device's own artifacts (`scripts/build/annibale_symvers.py`):** merges vmlinux CRCs mined from `boot_a.img` kallsyms, vendor-module CRCs read from the seven shipped stock `.ko`, and the stock module's own `__versions` table for the exporters this bundle does not ship (`qcom_iommu_util`, `qcom_va_minidump`, `sched-walt`, `hwid`). It refuses to continue unless all `569` stock modversions resolve with zero CRC mismatches (`569 0 0`).
- **Retargeted ABI gate:** `verify_ko_abi.py` derives the expected module name (`qca_cld3_kiwi_v2`) from the stock reference or `--expected-name` rather than hardcoding `qca_cld3_peach_v2`, and keeps all 13 checks (`this_module` 1536 @ 24, `cfg80211_ops` 1032, `wlan_drv_ops` 144/704, `pld_pcie_ops` 168, zero CFI externals).
- **`patches/annibale/0001` + `0002`:** regenerated against the `annibale-w-oss` tree so both apply with zero fuzz. `0002` keeps the `NO_RX_PKT_HDR_TLV` restitch guard (`CONFIG_NO_RX_PKT_HDR_TLV=y` in `sun_gki_kiwi-v2_defconfig`) and extends the monitor-coexistence conditions to `TARGET_TYPE_KIWI` (`31`) alongside `TARGET_TYPE_PEACH` (`37`).
- **New root bundle `poco-f8-pro-airdrop/`:** RAM-only KernelSU/Magisk zip with preflight against the `annibale` codename, kernel `6.6.118`, the stock `qca_cld3_kiwi_v2.ko` SHA-256 and the ten resident modules; `airdropctl`/`airdropd` were retargeted to `/sys/module/qca_cld3_kiwi_v2/parameters` and `/data/adb/poco-f8-pro-airdrop`.
- **No boot service (locked bootloader):** the `dada` boot hook, `LOAD_AT_BOOT`, boot-loop marker and guard are gone; `airdropd` is started on demand by `airdropctl`, and a reboot is the rollback. `--load-at-boot` is accepted but reported as ignored.
- **App:** resolves the new module path, defaults the AirDrop name to the device model, and adds the control-center tile through the existing button (no automatic pin). Bundle id is unchanged (`com.th0rgal.razrairdrop`), so the same APK serves both devices.
- **Build script `scripts/build/build_annibale_ko.sh`:** fetches clang r510928 and the Android build-tools by `git` sparse checkout when HTTP archive download is unavailable, clones the pinned Xiaomi trees, shims the two unpublished Xiaomi sub-trees so kconfig parses, and builds/verifies the baseline and AWDL modules.
- **Packaging:** `scripts/build/package_annibale_bundle.sh` assembles `poco-f8-pro-airdrop-magisk-v2.0.0-OS4.0.6.0-k6.6.118.zip` with `SHA256SUMS.txt` and the companion APK.

## [v1.9.0] — Mi Share-Style Super Island & History Cancel
- **Super Island Cancel Button:** Added a Mi Share-style circular progress ring (12-o'clock clockwise blue arc on dark-gray track) wrapping a white `X` cancel button on both sending and receiving HyperOS Super Island cards, plus a standard `Cancel` action in the Android notification shade.
- **History Page Cancel:** Active incoming and outgoing transfers on the History screen now show a red-tinted `X` cancel button directly on the row (and a **Cancel transfer** overflow menu item).
- **Real Backend Cancellation:**
  - `airdropctl cancel-send` tracks `send.pid`, terminates in-flight `owly send`, marks `tx_status.tsv` as `cancelled`, cleans up staging/Live Photo temp folders, releases ephemeral radio, and records the transfer as `Cancelled` in History.
  - `airdropctl cancel-receive` cleanly declines pending Ask prompts or aborts active `owly receive` transfers, removes partial `.owly-staging-*` directories, suppresses stale progress broadcasts, and restarts the receiver in the active `ask`/`auto` mode so AirDrop stays discoverable.

## [v1.8.2] — Bidirectional Live Photos (Motion Photo → Apple Live Photo)
- **Xiaomi Motion Photo → Apple Live Photo (`.pvt`):** `LivePhotoEncoder` splits Xiaomi `MVIMG_*.jpg` Motion Photos, strips MotionPhoto XMP, injects an Apple `MakerNote` content-identifier UUID into EXIF, remuxes the embedded video into a QuickTime `.MOV` with a `mebx` `still-image-time` metadata track and movie-level `com.apple.quicktime.content.identifier`, and generates `metadata.plist`.
- **Audio Support (v1.8.1):** Decodes outgoing Motion Photo AAC audio into native Apple QuickTime v2 `lpcm` (4096-frame chunks) so iOS/iPadOS Photos plays Live Photo sound natively.
- **Settings Toggle & Per-Share Checkbox (v1.8.2):** Added a global **Send Motion Photos as Live Photos** switch in Settings (default on) plus a per-share **Send as Live Photo** checkbox directly in the Share sheet whenever Motion Photos are selected.
- **`owly` Sender Support:** Maps `.pvt` bundle directories to `com.apple.private.live-photo-bundle`.

## [v1.7.5] — Incoming Apple Live Photo → Xiaomi Motion Photo with Audio
- **Live Photo Capability Advertisement (`0008-owly-live-photo-capabilities.patch`):** Updated `owly` mDNS flags to `0x3f9` (`SupportsIris` + `SupportsAssetBundle` + gzip upload), added `IsAirDropable: true`, `ReceiverModelName`, and Apple `PFMediaCapabilities` JSON so iOS/iPadOS sends full `.pvt` Live Photo bundles instead of flat JPEGs.
- **Bundle Extraction Fixes:** Skips macOS/iOS AppleDouble directory sidecars (`./._IMG_*.pvt`), supports hardlinked bundle entries, and reports accurate total size for directory bundles.
- **Motion Photo Conversion (`MotionPhotoConverter.kt`):** Converts received `.pvt` / `.photosasset` bundles into Xiaomi Gallery-compatible `MVIMG_*.jpg` Motion Photos, including a pure-Kotlin QuickTime `soun`/`lpcm` (v0/v1/v2) fallback parser + `MediaCodec` AAC LC encoder for Live Photo audio and unmodified HEVC B-frame (`ctts`) timestamps for smooth iPad playback.

## [v1.6.1] — Restore-on-Off & Stability Polish
- Added `--restore-on-off` (`Restore stock Wi-Fi driver when off`) setting to automatically swap back to the stock Xiaomi `.ko` whenever AirDrop is turned off.
- Improved `airdropd` idle/active polling, receiver restart reliability, and Settings/Share sheet UI polish.

## [v1.4.0] — HyperOS Super Island & Transfer History
- **HyperOS Super Island (`AirDropIsland.kt`):** Replaced the legacy `SYSTEM_ALERT_WINDOW` overlay (`AirDropIslandOverlay.kt`) with native Xiaomi HyperOS Focus Notification / Super Island live activities (`miui.focus.param` protocol v3) with Accept/Decline actions and live progress rings.
- **Transfer History (`HistoryScreen.kt`, `HistoryStore.kt`):** Added a persistent transfer history screen with thumbnails, file details, open-in-app / open-folder actions, and MediaStore app-ownership indexing in `airdropd` (no broad storage permissions needed).
- **Security Hardening:** Protected `AirDropBroadcastReceiver` with a signature-level permission (`com.th0rgal.razrairdrop.permission.CONTROL`).

## [v1.2.0] — Live Speed Profiles & Accurate Progress Reporting
- **`owly` Progress & Large Transfers (`0007-owly-android-progress-and-large-transfers.patch`):** Emits machine-readable `rx_status.tsv` / `tx_status.tsv` progress updates consumed by `airdropd`, replacing log scraping.
- **Live Speed Profiles:** Added switchable `max` (HT MCS7 65 Mbps + A-MSDU), `fast` (HT MCS4 39 Mbps + A-MSDU), and `compatible` (legacy OFDM 6 Mbps) TX profiles via `airdropctl set-config --speed`.

## [v1.1.0] — Xiaomi 15 (`dada`) Hardened Port
- Ported RAM-only concurrent AWDL driver (`qca_cld3_peach_v2-awdl.ko`, `5.2.1.119O`) to **Xiaomi 15 (`dada`)** running `xiaomi.eu OS3.0.307.0.WOCCNXM` on kernel `6.6.118-android15-Wild` (KernelSU / Magisk).
- Added device-specific patch (`patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch`), ABI verification receipts (`docs/abi-receipts/dada/`), stock config artifacts, and reproducible build scripts (`scripts/build/build_dada_*.sh`, `package_dada_magisk.sh`).
- Hardened module architecture: root-only `/data/local/tmp/awdl` & `/data/adb/xiaomi15-airdrop` (`0700`), strict preflight checks (device, kernel, stock `.ko` SHA-256, dependency modules, SoftAP guard), opt-in boot driver loading, boot-loop marker, and automatic rollback to stock Wi-Fi on any insmod/bring-up failure.
