# POCO F8 Pro (`annibale`) — Native AirDrop Port: Build Handoff

Self-contained handoff for building and validating a native Apple AirDrop (AWDL) kernel
driver module for the **POCO F8 Pro (`annibale`)**, a fork target of
[`Th0rgal/qualcomm-airdrop`](https://github.com/Th0rgal/qualcomm-airdrop) via
[`DarkXonline/qualcomm-airdrop`](https://github.com/DarkXonline/qualcomm-airdrop).

Everything in §1–§6 was **verified against the physical device or its dumped partitions**.
Sections marked **TO CONFIRM** are the only unknowns, and each one includes the exact
procedure to resolve it. Nothing here requires asking the device owner a question.

### This directory

`stock-artifacts/annibale/` is the complete handoff. Nothing is committed to git; move the
directory as a unit.

```
stock-artifacts/annibale/
├── PORT-ANNIBALE.md          this document
├── stock_ko_abi.json         --stock-json input for verify_ko_abi.py (569 modversions)
├── stock_ko_abi.txt          human-readable summary of the above
├── boot_ikconfig.config      kernel config, extracted from boot_a.img
├── config.gz                 device /proc/config.gz, verbatim
├── kernel_banner.txt         full kernel banner string
├── sun_perf.config           } from MiCode/Xiaomi_Kernel_OpenSource @ annibale-w-oss
├── annibale_perf.config      }   arch/arm64/configs/vendor/
├── vendor_ko_sha256.txt      hashes of all seven .ko
├── boot_a.img                boot v4, 96 MB
└── ko/                       the seven vendor modules, 29 MB
    ├── qca_cld3_kiwi_v2.ko   cfg80211.ko    cnss2.ko
    └── cnss_utils.ko         cnss_nl.ko     cnss_prealloc.ko    ipam.ko
```

Everything is present and hash-verified. All of the above except this document is untracked in
git and must stay that way. Start at §4.2 (hash re-verification), then §7.3 (`569 0 0`), then §9.

---

## 0. Status

| Item | State |
|---|---|
| Device recon | **done** |
| Stock ABI reference | **done** (`parse_ko` on stock `.ko` succeeds, all gate inputs known) |
| Source trees identified | **done** (exact Xiaomi branches, not CLO guesses) |
| Patch strategy | **done** (target file + hunk line numbers verified in tree) |
| `Module.symvers` assembly | **done** — `569 0 0`, see §18.1 |
| Kernel module build | **done** — baseline + AWDL, 13/13 ABI checks, see §18.4 |
| CI reproduction | **done** — module + `owly` + bundle on a stock runner, see §18.10 |
| Runtime / on-device bring-up | **works on hardware** — iPad→phone AirDrop transfer verified on 2.0.0 (§18.15) and again on 2.0.2 (§18.17) |

Do **not** start from `scripts/build/build_dada_ko.sh`. That script is the Xiaomi 15
(`dada` / `peach_v2`) port. `annibale` is `kiwi_v2`. Write a sibling script per §9.

---

## 1. Target device (VERIFIED)

| Field | Value |
|---|---|
| Codename | `annibale` |
| Board / Kleaf platform | `sun` (`xiaomi_sm8750_common.bzl`) |
| Model | `2510DPC44G` |
| SoC | Qualcomm SM8750-AB (Snapdragon 8 Elite) |
| OS | HyperOS 4, **Android 17** — `CP2A.260605.016`, incremental `OS4.0.6.0.XPKMIXM` |
| Fingerprint | `POCO/annibale_global/annibale:17/CP2A.260605.016/OS4.0.6.0.XPKMIXM:user/release-keys` |
| Region | `ro.miui.region=HK`, `ro.boot.hwc=GL` (Global / Hong Kong) |
| Bootloader | **LOCKED** — `ro.boot.flash.locked=1`, `ro.boot.verifiedbootstate=green` |
| Root | temp root (shark-en kernel exploit) + SukiSU Nova, NyaZygisk 2.6, Vector 2.2 |
| Play Integrity | must keep working — treat as a hard constraint |

### Kernel

```
Linux version 6.6.118-android15-8-g0908354dac1b-ab16143355-4k (kleaf@build-host)
(Android (11368308, +pgo, +bolt, +lto, +mlgo, based on r510928) clang version 18.0.0
(https://android.googlesource.com/toolchain/llvm-project 477610d4d0d988e69dbc3fae4fe86bff3f07f2b5),
LLD 18.0.0) #1 SMP PREEMPT Thu Aug 20 09:40:32 UTC 2026
```

`android15` here is the **GKI branch name** (`android15-6.6`), not the OS version. The
userland is Android 17. Do not let that confuse the config choice.

**Expected vermagic** (this is the value to hard-code in `verify_ko_abi.py --expected-vermagic`):

```
6.6.118-android15-8-g0908354dac1b-ab16143355-4k SMP preempt mod_unload modversions aarch64
```

**`localversion-android` file content** (used in §9):

```
-android15-8-g0908354dac1b-ab16143355-4k
```

### Wi-Fi

| Field | Value |
|---|---|
| Module | **`qca_cld3_kiwi_v2.ko`** (NOT `peach_v2`) |
| Driver version | **`5.2.1.119O`** — same as the Xiaomi 15's `peach_v2` |
| Size | 20 228 728 bytes |
| SHA-256 | `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd` |
| Stock vermagic | `6.6.57-android15-8-4k SMP preempt mod_unload modversions aarch64` |
| Signed | **no** (no `~Module signature appended~`) |
| `depends` | `cfg80211,cnss_prealloc,qcom_iommu_util,ipam,sched-walt,qcom_va_minidump,cnss_nl,hwid,cnss_utils,cnss2` |
| Firmware | `WCSS_VERSION 2219` in `hw/kiwi/v2/wcss_version.h` |

`hwid` has no `.ko` on disk yet **does** appear in `/sys/module` — it is built-in. The
dependency string is therefore only partly meaningful; see §12 for the correct runtime
check.

Resident modules (all ten verified present in `/sys/module` on device):

```
cfg80211 cnss2 cnss_nl cnss_prealloc cnss_utils hwid ipam
qcom_iommu_util qcom_va_minidump sched_walt
```

Note `rproc_qcom_common` and `qmi_helpers` are **absent** on this device, unlike `peach_v2`.

---

## 2. Why this port is expected to work

`kiwi_v2` is not a foreign driver generation. Its ABI and capability surface is
byte-identical or equivalent to `peach_v2` at the same `5.2.1.119O` version:

| Symbol | `peach_v2` (Xiaomi 15, known working) | `kiwi_v2` (annibale) |
|---|---|---|
| `wlan_hdd_cfg80211_ops` | 1032 | **1032** |
| `wlan_drv_ops` (pld_driver_ops) | 144 | **144** |
| `net_device_ops` / `wlan_mon_drv_ops` | 704 | **704** |
| `pld_pcie_ops` | 168 | **168** |
| `__this_module` | 1536 @ offset 24 | **1536 @ offset 24** |
| modversions entries | 581 | **569** |

Capability markers present in the stock `kiwi_v2.ko` (counts from `strings`):

| Marker | Result |
|---|---|
| `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` | present |
| `send_set_mac_addr_rx_filter_cmd_tlv` | present |
| `tgt_p2p_register_macaddr_rx_filter_evt_handler` | present |
| NDI / NAN datapath | 1044 hits |
| monitor mode (`dp_mon`, `mon_mode`) | 583 hits |
| `wlan_mon_drv_ops` | present |
| `awdl` | 0 (expected — the patch adds it) |

All three patch-0001 hook points exist verbatim in the stock `.ko`:
`hdd_open_adapter`, `hdd_close_adapter`, `osif_vdev_sync_register`,
`sme_check_for_duplicate_session`, `netif_tx_wake_all_queues`.

The `sun_gki_kiwi-v2_defconfig` already enables `CONFIG_FEATURE_MONITOR_MODE_SUPPORT=y`,
`CONFIG_QCACLD_FEATURE_NAN=y`, `CONFIG_FEATURE_COEX=y`, `CONFIG_IPA_OFFLOAD=y`,
`CONFIG_QCA_MONITOR_PKT_SUPPORT=y`.

---

## 3. Source pins (VERIFIED to exist)

### Wi-Fi driver — the exact tree this `.ko` was built from

```
https://github.com/MiCode/vendor_qcom_opensource_wlan
branch: annibale-w-oss
commit: 55250c04057d25d3939ae8334cca6908cde01832   (2026-03-13)
message: "Kernel: Xiaomi wlan changes for REDMI K90 / POCO F8 Pro Android W"
```

Top-level layout — this repo supplies **five** of the six things a build needs:

```
fw-api/                 → symlink as qcacld-3.0/api
platform/               → --wlan-platform-inc platform/inc
qca-wifi-host-cmn/      → symlink as qcacld-3.0/cmn
qcacld-3.0/
utils/
wlan-devicetree/
```

Only **dataipa** is external (§9.4).

### Kernel

```
https://github.com/MiCode/Xiaomi_Kernel_OpenSource
branch: annibale-w-oss
commit: f66f8c8bcbe38044fab61d44ea7f7c224f82b3ea
```

The tree's `Makefile` has `SUBLEVEL = 57`; the device runs `6.6.118`. Apply the same
`sed` the dada port uses (see §9.3).

Config fragments, `arch/arm64/configs/vendor/`:

| File | Lines |
|---|---|
| `annibale_perf.config` | 27 |
| `annibale_consolidate.config` | 15 |
| `sun_perf.config` | 422 |
| `sun_consolidate.config` | 32 |

`sun_perf.config` differs from the Xiaomi 15's by only 24 lines — same `sun` platform.

### Reference ports (read-only, for patch provenance)

| Repo | Use |
|---|---|
| `Th0rgal/qualcomm-airdrop` | original Razr 60 Ultra `peach_v2` port, `patches/0001`, `patches/0002` |
| `DarkXonline/qualcomm-airdrop` | Xiaomi 15 `dada` port — hardened module, boot-loop guard, `patches/dada/0002` |
| `thisismartinn/qualcomm-airdrop-xiaomi` | Xiaomi 17 Ultra `nezha` port — ACK 6.12.69, CI workflow, vendor-CRC tooling |

---

## 4. Artifacts on hand

All in the Taildrop folder that accompanied this handoff. Verify the hashes before use.

| File | Size | SHA-256 / notes |
|---|---|---|
| `boot_a.img` | 100 663 296 | Android boot v4, `header_size` 1584, `kernel_size` 36 801 024 |
| `vendor_boot_a.img` | 100 663 296 | `VNDRBOOT`. **Not needed** — vendor ramdisk plays no part in ABI |
| `config.gz` | 45 748 | `/proc/config.gz`; decompressed 211 882 B, sha256 `9aa0063c296300a886fe13c23b95030212c61587d790424151f1baaa9aa5de9d` |
| `qca_cld3_kiwi_v2.ko` | 20 228 728 | `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd` |
| `cfg80211.ko` | 2 628 952 | `61897087a3d9eaf45c8df0d5ec0e67bf34505e559e20e739e0fa1b3f5b0c3eee` |
| `cnss2.ko` | 1 169 936 | vendor module, 74 `__crc_*` |
| `cnss_utils.ko` | 33 936 | 16 `__crc_*` |
| `cnss_nl.ko` | 15 240 | 3 `__crc_*` |
| `cnss_prealloc.ko` | 25 408 | 7 `__crc_*` |
| `ipam.ko` | 6 188 272 | 293 `__crc_*` |

`boot_a.img` structure (parse with the same code as `extract_dada_stock.py`):

- offset 0: `ANDROID!`, `kernel_size` at +8 (u32 LE) = 36 801 024
- kernel blob starts at page boundary 4096, raw uncompressed ARM64 `Image` (starts `MZ`)
- `Linux version 6.6.118-…` banner at kernel offset 17 432 858
- `IKCFG_ST` marker at kernel offset **18 154 752**; gzip stream runs from `+8` to `IKCFG_ED`

Cross-check already performed: the IKCONFIG extracted from `boot_a.img` is **byte-identical**
to the supplied `config.gz`. The `.D02` hotfix suffix on the device does not desync the
boot partition from the published ROM lineage.

### 4.1 Already generated — present in this directory

`stock-artifacts/annibale/` — generated and validated during this handoff. Do not regenerate
unless a hash below fails to match.

| File | Notes |
|---|---|
| `stock_ko_abi.json` | the `--stock-json` input for `verify_ko_abi.py`; 569 modversion entries, key layout identical to `stock-artifacts/dada/stock_ko_abi.json` |
| `stock_ko_abi.txt` | human-readable summary of the above |
| `boot_ikconfig.config` | 211 882 B, sha256 `9aa0063c296300a886fe13c23b95030212c61587d790424151f1baaa9aa5de9d`, extracted from `boot_a.img` |
| `config.gz` | the device's `/proc/config.gz`, copied verbatim |
| `kernel_banner.txt` | full banner string |
| `annibale_perf.config`, `sun_perf.config` | from `MiCode/Xiaomi_Kernel_OpenSource` @ `annibale-w-oss`, `arch/arm64/configs/vendor/` |
| `vendor_ko_sha256.txt` | hashes of all seven `.ko` — the binaries themselves are **not** committed (repo precedent, matches the `nezha` port) |

**Validated:** `verify_ko_abi.py` was run against the stock `.ko` using this JSON. It parsed
cleanly and reported `this_module_size_match`, `this_module_name_offset_match`,
`cfg80211_ops_size_match`, `wlan_drv_ops_sizes_match`, `pld_pcie_ops_size_match`,
`zero_cfi_external_symbols`, `vermagic_flags_match` all `true`. That also demonstrates the
mechanism that lets a `6.6.57`-built module load on a `6.6.118` kernel: with
`CONFIG_MODVERSIONS=y`, the version prefix of vermagic is not compared, only the flags
suffix — which is why `--expected-vermagic` and the internal `vermagic_flags_match` check both
exist.

### 4.2 Driver inputs — present in `ko/` and alongside this file

All eight are already in place and hash-verified. They are deliberately **not** committed to
git: 125 MB total, ABI-locked to one ROM build, and no derivation value. This matches the
`nezha` port's "no binaries in git" rule. Keep them untracked:

```gitignore
stock-artifacts/annibale/ko/
stock-artifacts/annibale/*.img
```

```
stock-artifacts/annibale/ko/qca_cld3_kiwi_v2.ko
stock-artifacts/annibale/ko/cfg80211.ko
stock-artifacts/annibale/ko/cnss2.ko
stock-artifacts/annibale/ko/cnss_utils.ko
stock-artifacts/annibale/ko/cnss_nl.ko
stock-artifacts/annibale/ko/cnss_prealloc.ko
stock-artifacts/annibale/ko/ipam.ko
stock-artifacts/annibale/boot_a.img
```

Re-verify before use; a mismatch invalidates the whole ABI chain
(`cd stock-artifacts/annibale && sha256sum -c <(sed 's|  |  ko/|' vendor_ko_sha256.txt)`):

| File | Bytes | SHA-256 |
|---|---|---|
| `ko/qca_cld3_kiwi_v2.ko` | 20 228 728 | `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd` |
| `ko/cfg80211.ko` | 2 628 952 | `61897087a3d9eaf45c8df0d5ec0e67bf34505e559e20e739e0fa1b3f5b0c3eee` |
| `ko/cnss2.ko` | 1 169 936 | `2d3be12cd9a0d94c0bcba711a22177320efce065c4a3409b4b38eac664b0dcbb` |
| `ko/cnss_utils.ko` | 33 936 | `6cabab29beae26e02cdae4745592a6d16b90b453fee2d9fd60a987f67dbe181f` |
| `ko/cnss_nl.ko` | 15 240 | `7d9770d90ec2ef5d4c7678801ff16e982ac01f7b23aa42d0a1519d2f9fd1ce8e` |
| `ko/cnss_prealloc.ko` | 25 408 | `c67daf1ba4dc613ee35dd2a062d111eece5b86b88c31ca509622a1a774f1e876` |
| `ko/ipam.ko` | 6 188 272 | `c9f14a122590a417b7cc8e9ea2246341a13638da7723c948d59a809de82941f2` |
| `boot_a.img` | 100 663 296 | `e4a76e44783ff98dc0802876f7769cc84dd4ae0fdd139030d0f4fd38faab067e` |
| `config.gz` | 45 748 | `726dd5d33e7dc5ce33e35c90b1e88e3179cf0e7fb6c7864cb4de19f0a94fe0a4` |

All are plain read-only copies of `/vendor_dlkm/lib/modules/*.ko` and `/dev/block/by-name/boot_a`
taken with `su -c cp` / `su -c dd`. No personal data: verified free of serial numbers, MAC
addresses, IMEIs, e-mail addresses and build-host paths. The only long digit runs are clang
`.llvm.<hash>` suffix names. `boot_a.img` has an empty v4 cmdline and no `androidboot.serialno`.

**Add `stock-artifacts/annibale/ko/` and `stock-artifacts/annibale/*.img` to `.gitignore`
before dropping them in**, so they cannot be committed by accident.

Not needed: `vendor_boot_a.img` (the vendor ramdisk plays no part in ABI), and nothing else
from the source folder.

---

## 5. Kernel config facts that gate the build

From `config.gz` (VERIFIED):

| Symbol | Value | Consequence |
|---|---|---|
| `CONFIG_MODVERSIONS` | `y` | every external symbol needs a CRC |
| `CONFIG_MODULE_SIG` | `y` | — |
| `CONFIG_MODULE_SIG_FORCE` | **not set** | unsigned modules may load |
| `CONFIG_MODULE_SIG_PROTECT` | `y` | see §11.1 |
| `CONFIG_MODULE_SIG_ALL` | `y` | **must be disabled in our build** |
| `CONFIG_TRIM_UNUSED_KSYMS` | `y` | **must be disabled in our build** |
| `CONFIG_UNUSED_KSYMS_WHITELIST` | `"abi_symbollist.raw"` | **must be cleared** |
| `CONFIG_LTO_NONE` | `y` | no LTO; keep it that way |
| `CONFIG_CFI_CLANG` | `y` | **module must be built with CFI** |
| `CONFIG_ARM64_PTR_AUTH` | `y` | replicate |
| `CONFIG_SHADOW_CALL_STACK` | `y` | replicate |
| `CONFIG_KALLSYMS` / `KALLSYMS_ALL` | `y` / `y` | kallsyms mining from `boot_a.img` works |
| `CONFIG_DEBUG_INFO_BTF` / `_BTF_MODULES` | `y` / `y` | may be disabled for our module — BTF is not ABI |
| `CONFIG_IKCONFIG` / `_PROC` | `y` / `y` | config is authoritative |
| `CONFIG_CFG80211` | **not set** | `cfg80211` is a *vendor module*, not in-kernel |

That last row is the important trap: `CONFIG_NL80211_TESTMODE` and friends determine
`struct cfg80211_ops`'s size, and **cannot** be read from `config.gz`. Carry the same
overrides the dada port uses (§9.5) and prove the result against the 1032-byte check.

---

## 6. Stock ABI reference — target values

Produced by running the repo's own parser against the stock `.ko`
(`scripts/build/verify_ko_abi.py::parse_ko`). This is what the built module must reproduce:

```json
{
  "name": "qca_cld3_kiwi_v2",
  "vermagic": "6.6.57-android15-8-4k SMP preempt mod_unload modversions aarch64",
  "this_module_size": 1536,
  "this_module_name_offset": 24,
  "symbol_sizes": {
    "wlan_hdd_cfg80211_ops": [1032],
    "wlan_drv_ops": [144, 704],
    "pld_pcie_ops": [168]
  },
  "versions_count": 569,
  "undefined_count": 568,
  "cfi_undefined": [],
  "signature_trailer_present": false,
  "comment": "Android (11368308, +pgo, +bolt, +lto, +mlgo, based on r510928) clang version 18.0.0"
}
```

Note `vermagic` here is the **DDK base** (`6.6.57`), not the running kernel's. Both must be
tracked separately — `verify_ko_abi.py` already supports this via `--expected-vermagic`
plus its internal `vermagic_flags_match` check against the stock string's suffix.

---

## 7. `Module.symvers` assembly — the critical step

569 modversion symbols must resolve at modpost time with **exactly** the CRCs the stock
module expects. If any is missing, modpost writes CRC `0` and the module fails at `insmod`
with `disagrees about version of symbol`. If any is wrong, same failure.

Two sources:

### 7.1 vmlinux half — from `boot_a.img`

`CONFIG_KALLSYMS_ALL=y`, so `__crc_*` data symbols are in kallsyms.

Implement with the existing helper, which already handles 6.6 ARM64:

```python
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location("x", "scripts/build/extract_dada_stock.py")
x = importlib.util.module_from_spec(spec); spec.loader.exec_module(x)

d = Path("stock-artifacts/annibale/boot_a.img").read_bytes()
kernel = d[4096:4096 + int.from_bytes(d[8:12], "little")]
symvers = x.extract_vmlinux_symvers(kernel)   # {name: (crc_hex, export_type, namespace)}
```

`extract_vmlinux_symvers` locates `__start___ksymtab` / `__stop___ksymtab` /
`__start___ksymtab_gpl` / `__stop___ksymtab_gpl` (and the `_gpl_future` / namespace
variants) via kallsyms, then zips them with the `__crc_*` values. If it fails, the
fallback is to walk `__ksymtab_strings` and `__kcrctab` directly — the dada port did not
need the fallback on 6.6.118, but `annibale` is a different build of the same version, so
verify the returned dict is non-trivial (expect on the order of 10 000+ entries; the dada
artefact had 14 165 lines).

### 7.2 Vendor-module half — from the six `.ko`

For each of `cfg80211`, `cnss2`, `cnss_utils`, `cnss_nl`, `cnss_prealloc`, `ipam`:

- `__crc_<sym>` symbols are `NOTYPE LOCAL` with `st_value` = byte offset into a
  `__kcrctab`/`__kcrctab_gpl` section.
- `CONFIG_MODULE_REL_CRCS` is **not set**, so CRCs are full 64-bit absolute values.
- Read `<Q` at `section_offset + st_value` for the named section.

Emit lines in the standard format:

```
0x<crc:08x>\t<name>\t<module>\t<EXPORT_SYMBOL|EXPORT_SYMBOL_GPL>\t<namespace>
```

The third field is free-form; modpost only uses it for diagnostics. If the export type is
awkward to recover, `EXPORT_SYMBOL` is acceptable — the module's licence is
`Dual BSD/GPL`, so GPL-only resolution will not be refused. Namespaces should be preserved
where known; the AWDL module does not import any namespaced symbol, so an empty field is
fine if in doubt.

Priority reference: `thisismartinn/qualcomm-airdrop-xiaomi`,
`scripts/build/nezha_vendor_symvers.py` and `nezha_stock_symvers.py` implement exactly this
pattern, including `KBUILD_EXTRA_SYMBOLS` generation.

### 7.3 Merge and self-validate **before** any compile

This is the gate that makes or breaks the port, and it needs no compiler:

```python
stock = parse_ko(Path("qca_cld3_kiwi_v2.ko"))["versions"]      # 569 entries
symvers = {**vmlinux_half, **vendor_half}

missing = [k for k in stock if k not in symvers]
mismatch = {k: (stock[k], symvers[k]) for k in stock if k in symvers and stock[k] != symvers[k]}
print(len(stock), len(missing), len(mismatch))
```

**Pass criterion: `569 0 0`.** Anything else means the CRC decode is wrong — fix it here,
not after a 20-minute build. Expect a handful of symbols to legitimately need
`--ignore-missing-stock`; the dada port needed exactly four:
`get_hw_country_version,get_hw_version_platform,nf_register_net_hooks,nf_unregister_net_hooks`.
Check whether annibale needs the same set or a different one, and record it.

Output: `stock-artifacts/annibale/Module.symvers` (plus the merged JSON receipt).

---

## 8. Patch strategy

### 8.1 `0001` — qcacld-3.0 concurrent AWDL

- File: `patches/0001-qcacld-3.0-sm8750-concurrent-awdl.patch` (1884 lines)
- Path prefix: `a/components/...`, `a/core/hdd/...` → apply with `-C qcacld-3.0/`
- SoC-level, not chip-specific. `nezha` (a different chip, 6.12, newer qcacld) applied all
  hunks with offsets up to +263 lines and only hand-merged **one** rejected hunk: the
  `hdd_awdl_ndi_create/destroy` block appended after `hdd_ndp_peer_departed_handler()` in
  `wlan_hdd_nan_datapath.c`. Expect the same order of trouble here and nothing worse.
- Creates `core/hdd/src/wlan_awdl_api.h`, `core/hdd/src/wlan_hdd_awdl.h`,
  `core/wma/src/wma_awdl_bridge.h`; modifies `target_if_p2p.c`, `wlan_hdd_main.c`,
  `wlan_hdd_nan_datapath.c`, `wma_data.c`, `wma_dev_if.c`.
- Provides the `awdl_*` module parameters and the three predicates patch 0002 calls:
  `hdd_awdl_mon_coexist_owned()`, `hdd_awdl_mon_regular_rx()`, `hdd_awdl_mon_mo_data_rx()`.
  They resolve inside the same module, so no `EXPORT_SYMBOL` is required.

### 8.2 `0002` — qca-wifi-host-cmn monitor coexistence

Use **`patches/dada/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist-5.2.1.119O.patch`**.
Its content is correct for `annibale`; do not import the `nezha` copy.

Verified facts in the `annibale-w-oss` tree:

| Item | Location |
|---|---|
| `dp_rx_mon_dest_1.0.c` | exists |
| `dp_rx_mon_restitch_mpdu_from_msdus()` | line **1750** |
| hunk-1 context (`rx_desc = qdf_nbuf_data(head_msdu);` etc.) | line **1869** — the patch's hunk is `@@ -1869,6 +1869,14 @@`, i.e. **zero offset** |
| `dp_rx_mon_restitch_mpdu()` dispatcher | line 2525 (this is the symbol visible in the `.ko`) |
| `dp_update_num_mac_rings()` | `dp_mon_filter.c` line 300 |
| `dp_mon_ht2_rx_ring_cfg()` | `dp_mon_filter.c` line 313 |
| guard | `dp_mon_mode_local_pkt_capture(soc)` at line 324 |

The guard name is why the **dada** variant is correct and the **razr** variant is not.
`patches/0002-qca-wifi-host-cmn-peach-awdl-mon-coexist.patch` (razr) still uses
`dp_mon_skip_filter_config(soc)` and will not apply. All three published variants carry the
same `awdl_lmac` LMAC-awareness block (`awdl_lmac = -1`, no forcing), so nothing is lost by
using the dada copy. Hunk 2–4 offsets will land around −8 to −19 lines; `git apply` absorbs
that.

Apply from the `qca-wifi-host-cmn/` directory (its paths are `a/dp/...`), not from the wlan
repo root.

> **Correction to earlier reasoning:** `dp_rx_mon_restitch_mpdu_from_msdus` is *absent from
> the `.ko` symbol table* because the compiler inlined it into the `dp_rx_mon_restitch_mpdu`
> dispatcher. It was never removed or renamed. The patch target is the file named in the
> patch, at the line the patch claims.

### 8.3 Two known edits inside `0002`

**(a) `NO_RX_PKT_HDR_TLV` guard — resolve this first (TO CONFIRM).**

`hal/wifi3.0/kiwi/hal_kiwi.c:773` and `hal/wifi3.0/peach/hal_peach.c:1275` both reference
the macro under `#ifdef`, so the define lives elsewhere. Find it:

```bash
cd wlan-ann            # full (non-blob-filtered) checkout
git grep -n "define NO_RX_PKT_HDR_TLV"
git grep -rn "NO_RX_PKT_HDR_TLV" -- 'qca-wifi-host-cmn/hif/*' 'qca-wifi-host-cmn/qdf/*' 'qca-wifi-host-cmn/dp/*'
```

- If defined for the `sun`/`kiwi-v2` build → keep hunk 1. It is **correctness-critical**:
  without it the code calls `hal_rx_desc_get_80211_hdr()` on a descriptor with no 802.11
  header TLV, reads a garbage offset, and can deliver corrupt frames to `awdlmon0`.
- If not defined → delete hunk 1. The TLV is present and the path is fine.

Check `CONFIG_QCA_WIFI_MONITOR_MODE_NO_MSDU_START_TLV_SUPPORT=y` (already on in
`sun_gki_kiwi-v2_defconfig`) as a related but distinct knob; it concerns MSDU_START, not the
802.11 header TLV. Do not treat it as a substitute.

**(b) `TARGET_TYPE_PEACH` → include kiwi.**

The LMAC block in `0002` contains:

```c
if (awdl_lmac >= 0 && target_type == TARGET_TYPE_PEACH && …
```

Extend the condition to accept the kiwi target. Locate the enum first:

```bash
git grep -n "TARGET_TYPE_PEACH" -- 'qcacld-3.0/*' 'fw-api/*'
```

then use the kiwi member alongside `PEACH` (e.g. `(target_type == TARGET_TYPE_PEACH ||
target_type == TARGET_TYPE_KIWI)`), or the exact member name the enum provides. Do not
force `awdl_lmac` to a fixed value: `nezha` commit `fb02447` reverted a forced `awdl_lmac=1`
after finding **WCN7851 Ch 149 RX lives on LMAC 0**. Keep the discovery logic, drop any
constant.

### 8.4 Optional

`thisismartinn/qualcomm-airdrop-xiaomi` `patches/nezha/0003-qcacld-3.0-nezha-awdl-bw-he.patch`
adds an `awdl_bw` parameter (20/40/80/160, default 20, 5 GHz only). Both older patches
hard-code 20 MHz. Port after the base transfer works, not before.

---

## 9. Build

### 9.1 Toolchain

clang **r510928** (Android 11368308, clang 18.0.0, LLD 18.0.0) — named verbatim in the
device kernel banner and identical to what the dada port used. Fetch the way
`build_dada_ko.sh` does:

```
https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/main-kernel-build-2024/clang-r510928.tar.gz
https://android.googlesource.com/kernel/prebuilts/build-tools/+archive/refs/heads/main/linux-x86.tar.gz
https://android.googlesource.com/platform/prebuilts/build-tools/+archive/refs/heads/main-kernel-build-2024/linux-x86.tar.gz
https://android.googlesource.com/platform/prebuilts/build-tools/+archive/refs/heads/main-kernel-build-2024/common/bison.tar.gz
```

A system `clang 21` will **not** work; CFI and `-mllvm` flags differ.

### 9.2 Layout

```
$WORK/src/wlan/            <- vendor_qcom_opensource_wlan @ annibale-w-oss
$WORK/src/kernel-msm/      <- Xiaomi_Kernel_OpenSource @ annibale-w-oss
$WORK/src/dataipa/         <- external, see 9.4
$WORK/kbuild-out/          <- O=
```

Inside `$WORK/src/wlan`:

```bash
ln -sfn ../qca-wifi-host-cmn qcacld-3.0/cmn
ln -sfn ../fw-api           qcacld-3.0/api
```

### 9.3 Kernel output preparation

Reuse `build_dada_ko.sh` steps 3–4 with these substitutions:

```bash
sed -i 's|^SUBLEVEL = .*|SUBLEVEL = 118|' "$WORK/src/kernel-msm/Makefile"

KBUILD_OUT="$WORK/kbuild-out"
cp stock-artifacts/annibale/boot_ikconfig.config "$KBUILD_OUT/.config"
# append, in this order:
#   arch/arm64/configs/vendor/sun_perf.config
#   arch/arm64/configs/vendor/annibale_perf.config
printf '%s\n' '-android15-8-g0908354dac1b-ab16143355-4k' > "$KBUILD_OUT/localversion-android"
```

then the same hostile-default flips the dada script performs:

```
CONFIG_LOCALVERSION_AUTO      -> not set
CONFIG_LOCALVERSION=""        (localversion-android supplies the string)
CONFIG_MODULE_SIG_ALL         -> not set
CONFIG_UNUSED_KSYMS_WHITELIST -> ""
CONFIG_TRIM_UNUSED_KSYMS      -> not set
```

If `pahole` is unavailable, also set `CONFIG_DEBUG_INFO_BTF_MODULES -> not set`. Module BTF
is not part of ABI; the only effect is a `.BTF` section delta in the diff, which is
harmless. Keep `CONFIG_DEBUG_INFO_BTF` for the reference config unless it breaks the build.

Then:

```bash
make -C "$WORK/src/kernel-msm" O="$KBUILD_OUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION="" olddefconfig
make -k -C "$WORK/src/kernel-msm" O="$KBUILD_OUT" -j"$JOBS" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION="" prepare scripts
cp stock-artifacts/annibale/Module.symvers "$KBUILD_OUT/Module.symvers"
```

`Module.symvers` from §7 must be copied in **before** the module build, and the module
build must not regenerate it (`KBUILD_EXTRA_SYMBOLS` is the alternative if you prefer).

> If `extract_vmlinux_symvers` proves unusable, the fallback is to build `net/rfkill/rfkill.ko`
> in-tree so modpost emits a complete `KOUT/Module.symvers` for vmlinux, then merge the
> vendor half on top. That is what nezha did. It costs a full kernel compile (25–30 GB,
> 20–30 min) and they still never closed vmlinux CRC parity (203 mismatches outstanding).
> Prefer the kallsyms route; `boot_a.img` makes it possible.

### 9.4 dataipa headers

`--dataipa-inc` is required by `gen_ddk_kbuild.py`. The wlan repo does not ship dataipa.

Try in order:
1. CLO `https://git.codelinaro.org/clo/la/platform/vendor/opensource/dataipa.git`
   tag `LA.VENDOR.15.4.0.r1-15500-pakala.0` — what the dada port used. Use
   `drivers/platform/msm/include`.
2. If headers are missing symbols, `MotorolaMobilityLLC/kernel-msm-techpack-dataipa`
   tag `MMI-V2VL35.42-60-14` @ `53823cd` plus the shim in
   `thisismartinn/qualcomm-airdrop-xiaomi` `scripts/build/nezha-compat/`
   (`ipa_wdi_outstanding.h.inc` supplies `ipa_wdi_get_outstanding_buffers` and
   `struct ipa_wdi_outstanding_buffs`, which the Motorola headers lack).

Annibale's stock `ipam.ko` is on hand, so the shim's struct layout can be verified rather
than guessed: dump `ipa3_get_outstanding_buffers_wdi3` and confirm the write pattern.

### 9.5 Module build

```bash
python3 scripts/build/gen_ddk_kbuild.py \
  --qcacld-dir   "$WORK/src/wlan/qcacld-3.0" \
  --kernel-src   "$WORK/src/kernel-msm" \
  --kernel-out   "$KBUILD_OUT" \
  --wlan-platform-inc "$WORK/src/wlan/platform/inc" \
  --dataipa-inc  "$DATAIPA_INC" \
  --kernelversion 6.6.118 \
  --target  sun \
  --variant gki \
  --chipset kiwi-v2 \
  --disable-panic-on-bug
```

`--target sun --variant gki --chipset kiwi-v2` resolves to
`qcacld-3.0/configs/sun_gki_kiwi-v2_defconfig`, which exists.

`gen_ddk_kbuild.py`'s hardcoded overrides (from the dada port) — keep them and **verify each
against §6 rather than trusting them**:

```
CONFIG_NL80211_TESTMODE       = y   (decides struct cfg80211_ops size; must yield 1032)
CONFIG_CNSS2_SSR_DRIVER_DUMP  = y
CONFIG_CNSS_HW_SECURE_DISABLE = y
CONFIG_CNSS_HW_SECURE_SMEM    = y
CONFIG_CNSS2_SMMU_DB_SUPPORT  = y
CONFIG_CNSS2_QMI              = y
CONFIG_PANIC_ON_BUG           = n
CONFIG_WLAN_WARN_ON_ASSERT    = n
```

**CFI is mandatory**: `CONFIG_CFI_CLANG=y` on the device. The module must carry kcfi
preambles or it will not load. Do not add `-fno-sanitize=kcfi`. The stock module reports
`cfi_undefined: []`, which is the expected shape for a correct CFI build.

Then:

```bash
make -C "$WORK/src/kernel-msm" O="$KBUILD_OUT" M="$WORK/src/wlan/qcacld-3.0" \
  ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION="" KBUILD_MODPOST_WARN=0 -j"$JOBS" modules
llvm-strip --strip-debug -o out/qca_cld3_kiwi_v2-awdl.ko \
  "$WORK/src/wlan/qcacld-3.0/qca_cld3_kiwi_v2.ko"
```

Build **twice**: an unpatched `-baseline.ko` first, then the patched `-awdl.ko`. The baseline
is the control — if it does not pass the ABI gate, the patch is not the problem.

### 9.6 Verification

```bash
python3 scripts/build/verify_ko_abi.py out/qca_cld3_kiwi_v2-awdl.ko \
  --stock-json stock-artifacts/annibale/stock_ko_abi.json \
  --symvers    stock-artifacts/annibale/Module.symvers \
  --expected-vermagic "6.6.118-android15-8-g0908354dac1b-ab16143355-4k SMP preempt mod_unload modversions aarch64" \
  --ignore-missing-stock "<fill in from §7.3>" \
  --out out/awdl_abi_report.json
```

All thirteen checks must be `true`:

```
vermagic_match  vermagic_flags_match  name_match
this_module_size_match  this_module_name_offset_match
zero_unknown_symbols  zero_symvers_crc_mismatches  zero_stock_crc_mismatches
zero_cfi_external_symbols
cfg80211_ops_size_match  wlan_drv_ops_sizes_match  pld_pcie_ops_size_match
zero_missing_stock_symbols
```

Expected built values: `name = qca_cld3_kiwi_v2`, `this_module_size = 1536`,
`name_offset = 24`, `symbol_sizes = {1032, [144,704], 168}`.

### 9.7 Hardcoded `peach` / `dada` values that must be retargeted

The shared tooling was written for `dada` and will fail in confusing ways if these are not
changed. Complete list as of this handoff:

| File | Line | Current | Needed |
|---|---|---|---|
| `scripts/build/verify_ko_abi.py` | **175** | `built["name"] == "qca_cld3_peach_v2"` | `"qca_cld3_kiwi_v2"`, or add `--expected-name` |
| `scripts/build/gen_ddk_kbuild.py` | 168 | `--chipset` default `peach-v2` | pass `--chipset kiwi-v2` (or change default) |
| `scripts/build/gen_ddk_kbuild.py` | 2, 121 | docstring / generated header text | cosmetic |
| `scripts/build/package_magisk_module.sh` | 10, 30, 45, 49 | `qca_cld3_peach_v2-awdl.ko` | `qca_cld3_kiwi_v2-awdl.ko` |
| `build_dada_ko.sh` | 144 | `qcacld-3.0/qca_cld3_peach_v2.ko` | `qca_cld3_kiwi_v2.ko` (name comes from the wlan tree's MODNAME) |

`gen_ddk_kbuild.py` defaults for `--target` (`sun`) and `--variant` (`gki`) are already
correct for this device.

**Failure mode if line 175 is missed:** `name_match: false` in an otherwise-green report.
This was observed empirically during this handoff — the stock `.ko` compared against itself
returns `name_match: false` purely because of that hardcode. Do not chase it as an ABI fault.

Also note the module filename changes: everything that reads or stages
`qca_cld3_peach_v2-awdl.ko` must be updated, and the runtime sysfs path becomes
`/sys/module/qca_cld3_kiwi_v2/parameters/awdl_*`.

---

## 10. Delivery model — read this before writing any module logic

The device has **temp root and a locked bootloader**. That eliminates the entire
boot-service half of the `dada` module design.

| `dada` module feature | Decision for `annibale` |
|---|---|
| `service.sh` boot hook | **drop** — no boot-time root exists |
| `LOAD_AT_BOOT` / `AUTO_START` | **drop** |
| boot-loop guard, `.load_pending` marker | **drop** — reboot *is* the rollback |
| Magisk/KernelSU zip installer hooks | optional; ship a plain root bundle + APK |
| `sepolicy.rule` via module installer | apply at runtime or avoid |
| `airdropctl load` after gaining root | **the only entry point** |

Verified enablers: `cat /proc/sys/kernel/modules_disabled` = `0`, and `/system/bin/insmod`,
`/system/bin/rmmod`, `/system/bin/dmesg` all exist.

Reversal is always a reboot. Nothing may be written to `/vendor`, `/vendor_dlkm`,
`/boot`, or `/system`. Play Integrity reads boot state and key attestation; loading a module
changes neither, so `verifiedbootstate` stays `green` and `flash.locked` stays `1`.
`/proc/sys/kernel/tainted` will change and is not read by PI.

Root is per-boot-session. Confirm that `su` survives killing the exploit/Terminal process
before designing anything that keeps `owly receive` alive for hours; if root turns out to be
one-shot, the receiver must be parented to a long-lived process and the design changes (the
AirDrop feasibility itself does not).

---

## 11. Runtime landmines

### 11.1 `MODULE_SIG_PROTECT=y`

`CONFIG_MODULE_SIG_PROTECT` restricts unsigned modules to symbols exported by other
*unsigned* modules plus the unprotected stable-KMI list. It is **not** a blocker here:

| Device | `MODULE_SIG_PROTECT` | Unsigned out-of-tree module loads |
|---|---|---|
| POCO F8 Pro (`annibale`) | `y` | expected yes (see below) |
| Xiaomi 15 (`dada`) | `y` | **yes — shipped and working** |
| Razr 60 Ultra | not set | yes — shipped and working |

Both stock `cfg80211.ko` and the stock wlan `.ko` are **unsigned** (§1, §4), so
`cfg80211.ko` counts as a vendor module and its exports are available to us. The Xiaomi 15
port already loaded an unsigned DDK-built module on a `PROTECT=y` kernel.

Failure mode if a protected symbol is touched — graceful, no panic:

```
qca_cld3_kiwi_v2: Protected symbol: <name> (err -13)
```

If this appears, the symbol is outside the unprotected list. Options: avoid it, or route
through a vendor-exported helper. Do not attempt to sign with the OEM key.

### 11.2 Monitor path version

Both `dp_rx_mon_process_1_0` and `dp_rx_mon_process_2_0` are compiled into the stock
`.ko`, as are `dp_mon_filter_reset_mon_mode_1_0` and
`dp_mon_filter_reset_rx_mon_mode_2_0`. Which one runs is a DP-handle decision at runtime,
not a link-time one. Expect to instrument.

### 11.3 `rx_pkt_tlv_size` precondition

`dp_mon_awdl_preserve_sta_offsets()` opens with:

```c
if (!soc->rx_pkt_tlv_size || soc->rx_pkt_tlv_size != soc->rx_mon_pkt_tlv_size)
    return QDF_STATUS_E_FAILURE;
```

This equality held on `peach`. A different chip can differ, and if it does the coexist
strategy fails silently. Instrument both fields before concluding anything about the patch.

### 11.4 SoftAP

`WCN7851` cannot run SoftAP and the AWDL monitor vdev concurrently. The `dada` preflight
blocks on active hotspot; keep that check.

### 11.5 Config file location

There is no `/vendor/etc/wifi/WCNSS_qcom_cfg.ini`. It is namespaced per chip:

```
/vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini
```

Sibling directories `peach`, `peach_v2`, `qca6750`, `wcn7750` also exist. Firmware lives in
`/vendor/firmware_mnt/image/kiwi/` (both `kiwi` and `peach` are shipped).

---

## 12. Runtime preflight values

| Check | Value |
|---|---|
| `ro.product.device` | `annibale` |
| kernel prefix | `Linux version 6.6.118` |
| stock `.ko` path | `/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko` |
| stock `.ko` sha256 | `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd` |
| required modules | the ten in §1, checked via `/sys/module/<name>` |
| module sysfs params | `/sys/module/qca_cld3_kiwi_v2/parameters/awdl_*` |
| hotspot guard | required |

Do **not** derive the required-module list from `modinfo depends` — `hwid` is built-in and
has no `.ko`. Check `/sys/module` presence instead, which works for both.

---

## 13. App-side notes

`android-app/` needs no geometry work: `AirDropIsland.kt` drives the HyperOS Super Island
through `miui.focus.param` v3 and `content://miui.statusbar.notification.public`, and derives
the camera-ring size from the display cutout. It is device-agnostic apart from naming.

What does need attention:

- The framework is **HyperOS 4 / Android 17**. The island protocol in the app is v3. Verify
  the protocol version advertised by `SystemUI` on this build before trusting the island;
  if it has moved, the fallback path is a standard notification.
- Bundle id stays `com.spookysrv.annibale_airdrop` (shared with the upstream app). Paths
  `xiaomi15-airdrop` / `data/adb/xiaomi15-airdrop` should be renamed to
  `poco-f8-pro-airdrop` consistent with dropping `dada` support.
- `build_android_app.sh` targets SDK 35 / build-tools 35.0.0. Fine on A17 devices, but
  `targetSdk` behaviour changes for notifications and nearby-devices permissions.

---

## 14. Open items, with resolution procedure

| # | Item | How to resolve |
|---|---|---|
| 1 | Is `NO_RX_PKT_HDR_TLV` defined for the kiwi build? | §8.3(a) — `git grep` a full checkout; decide keep/drop of hunk 1 |
| 2 | Correct enum member for the kiwi target type | §8.3(b) — `git grep TARGET_TYPE_PEACH/X` |
| 3 | Which symbols need `--ignore-missing-stock` | §7.3 — the self-validating 569-entry check names them exactly |
| 4 | dataipa header source | §9.4 — try CLO tag, fall back to Motorola + shim |
| 5 | `TARGET_TYPE_*` / defconfig symbol drift | compare `sun_gki_kiwi-v2_defconfig` against what `gen_ddk_kbuild.py` resolves and log the delta |
| 6 | Island protocol version on HyperOS 4 | query the `miui.statusbar.notification.public` provider on device |
| 7 | Whether root persists for the boot session | kill the exploit process, then `su -c id` |
| 8 | Which monitor path is live at runtime | read `awdl_status` / instrument `dp_mon_ht2_rx_ring_cfg` as `nezha` did in `fed0fb4` |

---

## 15. Risks, ranked, with abort criteria

1. **Firmware capability (the real go/no-go).** Whether this silicon accepts NDI + monitor
   vdev concurrency and emits `00:17:f2` Action / `0x0088` QoS-Data frames is not answerable
   from any symbol survey. Gate: bring up `awdlmon0`, then a peer sync against an iPhone.
   **Abort** if the firmware rejects vdev creation or drops all AWDL TX.
2. **Protected-symbol rejection** (§11.1). Surfaces as `err -13` at `insmod`. Diagnosable,
   not fatal — pick different symbols.
3. **`rx_pkt_tlv_size` mismatch** (§11.3). Silent; needs instrumentation.
4. **Panic during driver swap.** Reboots; stock Wi-Fi returns untouched; re-run the exploit.
   Nothing is ever written to a partition, so this is never unrecoverable.
5. **Throughput.** No Xiaomi device has ever measured AirDrop throughput in this project.
   Defaults are tuned for correctness. Do not claim "native speed".

---

## 16. Host constraints that shaped this handoff

The originating machine could not build: largest mount had 25 GB free at 98 % used, nothing
above 30 GB, 2 GB RAM available of 14 GB, and system clang 21 (wrong). That is why §9 is
written to be run elsewhere, and why the `boot_a.img` kallsyms route (§7.1) is preferred over
the reference-kernel build — it removes the largest disk and time cost.

CI pattern worth copying: `thisismartinn/qualcomm-airdrop-xiaomi`
`.github/workflows/nezha-build.yml` — builds the `.ko`, runs the ABI diff, attaches artefacts
to a **draft release**, commits no binaries. Adapt for 6.6.118.

---

## 17. Provenance

- Device fields, kernel banner, module facts, `/sys/module` set, file paths: read directly
  from the device over `adb`/root by the device owner.
- `boot_a.img` parse, IKCONFIG extraction and cross-check: performed during this handoff;
  extracted config is byte-identical to the supplied `config.gz`.
- Struct sizes, modversion count, `cfi_undefined`, signature state: produced by
  `scripts/build/verify_ko_abi.py::parse_ko` against the stock `qca_cld3_kiwi_v2.ko`.
- Patch hunk line numbers and guard names: read from
  `MiCode/vendor_qcom_opensource_wlan` @ `annibale-w-oss`.
- `MODULE_SIG_PROTECT` semantics: `kernel/module/Kconfig` and `kernel/module/main.c` in
  `MiCode/Xiaomi_Kernel_OpenSource` @ `annibale-w-oss`.
- Prior-art behaviour: `Th0rgal/qualcomm-airdrop`, `DarkXonline/qualcomm-airdrop`,
  `thisismartinn/qualcomm-airdrop-xiaomi` (`docs/NEZHA.md`, `docs/NEZHA-CHECKS.md`).

---

## 18. Implementation status (this repository)

Everything below was produced here, in this tree, against the artifacts in
`stock-artifacts/annibale/`. It is written as corrections and confirmations to §§0–17,
not as a replacement for them.

### 18.1 `Module.symvers` — gate result `569 0 0`

`scripts/build/annibale_symvers.py` merges three CRC sources and refuses to write a usable
table unless every stock modversion resolves:

| Source | Symbols | Notes |
|---|---|---|
| vmlinux, CRC-mined from `boot_a.img` kallsyms | 9 116 exported, 9 123 used | `KALLSYMS_ALL=y`, so `__ksymtab*` / `__kcrctab*` zip directly against `__crc_*` |
| vendor `.ko` (`cfg80211`, `cnss2`, `cnss_nl`, `cnss_prealloc`, `cnss_utils`, `ipam`) | 543 | `__crc_<sym>` symbols, `EXPORT_SYMBOL_GPL` recovered from the `__kcrctab_gpl` section name |
| stock `qca_cld3_kiwi_v2.ko` `__versions` | 7 (backfill) | exporters whose `.ko` is not in this bundle |

**Correction to §7.2:** the vendor `__kcrctab` entries are **4-byte**, not 64-bit. Reading
`<Q` yields 139 CRC mismatches; reading `<I` yields zero. The script probes both widths and
picks the one that reproduces the stock reference, so a future tree with
`CONFIG_MODULE_REL_CRCS=y` still works.

**The seven backfilled symbols** — all imported by stock, all exported by modules this
handoff does not ship (`qcom_iommu_util`, `qcom_va_minidump`, `sched-walt`, `hwid`):

```
get_hw_country_version  get_hw_version_platform  qcom_iommu_get_mappings_configuration
qcom_va_md_add_region   qcom_va_md_register      qcom_va_md_unregister
walt_get_cpus_taken
```

Their CRC is taken from the stock module's own `__versions`, which is authoritative: the stock
`.ko` loaded against exactly those exporters on this ROM, so the value it recorded is the value
the kernel compares ours against. `--no-backfill` reproduces the strict view (`569 7 0`).
Unlike the dada port, `nf_register_net_hooks` / `nf_unregister_net_hooks` **do** resolve here
(they are vmlinux exports).

### 18.2 §8.3(a) resolved — keep the `NO_RX_PKT_HDR_TLV` hunk

`CONFIG_NO_RX_PKT_HDR_TLV=y` in `qcacld-3.0/configs/sun_gki_kiwi-v2_defconfig:144`, and
`qcacld-3.0/configs/config_to_feature.h:1732` defines `NO_RX_PKT_HDR_TLV (1)` under it. Hunk 1
of `0002` is therefore correctness-critical on `kiwi_v2` and is kept.

### 18.3 §8.3(b) resolved — `TARGET_TYPE_KIWI` is 31

`qca-wifi-host-cmn/hif/inc/target_type.h:75` defines `TARGET_TYPE_KIWI 31`; `PEACH` is 37
(`:103`). Both coexistence conditions in `dp_mon_ht2_rx_ring_cfg()` now read
`(target_type == TARGET_TYPE_PEACH || target_type == TARGET_TYPE_KIWI)`. `awdl_lmac` discovery
is untouched — no forced LMAC value.

### 18.4 Patches and build

`patches/annibale/0001-qcacld-3.0-kiwi-concurrent-awdl.patch` and
`patches/annibale/0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch` are
regenerated from the pinned `annibale-w-oss` tree and apply with **zero fuzz**
(`git -C <wlan> apply <patch>`). `0001` differs from the shared SoC patch only in hunk offsets
and one context line: `wlan_hdd_del_monitor()` in `wlan_hdd_main.c` ends `hdd_close_adapter(...)`
followed directly by `}`, with no trailing blank line, so `hdd_awdl_on_mon_stop(adapter)` is
inserted there by hand and the hunk regenerated.

`scripts/build/build_annibale_ko.sh` performs §9 end to end. Two things it has to shim that
§9 does not mention:

1. `drivers/misc/Kconfig` sources `drivers/misc/hwid/Kconfig`, and
   `drivers/power/supply/Kconfig` sources `drivers/power/supply/mca/Kconfig`, but neither tree
   is published — the latter is a symlink into `vendor/xiaomi/proprietary/mca/`. Both are
   replaced with empty `Kconfig` + `Makefile` shims so `olddefconfig` can parse. No CONFIG
   symbol for either appears in the device config, so nothing is lost.
2. `make prepare scripts` does not produce `$KBUILD_OUT/scripts/module.lds` here, which makes
   `Makefile.modfinal` report `No rule to make target 'qca_cld3_kiwi_v2.ko'`. The script
   preprocesses `scripts/module.lds.S` explicitly (same step `build_dada_ko.sh` already had).
   `bc` is taken from the platform build-tools (`gavinhoward-bc`), `pahole` from the kernel
   build-tools.

### 18.4b `0003` — Global-build EDCA parity (verified against the stock module)

Xiaomi's stock driver disables the CN-only EDCA parameter sets on non-CN builds, and the
published OSS tree does not. That gate is visible in `stock-artifacts/annibale/ko/qca_cld3_kiwi_v2.ko`:

```
1a68f4:  bl  get_hw_country_version          ; only call site in the whole module
1a68f8:  mov w21, w0
1a690c:  mov w9, #0x1c1c                     ; psoc cfg slot of "gEnableEdcaParams"
1a6918:  ldrb w8, [x8, x9]
1a691c:  strb w8, [x20, #0x3d0]              ; edca_params->enable_edca_params = ini value
...
1a6a6c:  cbz w21, 0x1a6a90                   ; CN build (country version 0): keep the ini value
1a6a88:  strb wzr, [x20, #0x3d0]             ; non-CN build: force it to 0
1a6a8c:  bl  qdf_trace_msg                   ; "%s: set enable_edca_params 0 due to not CN build"
```

`strings` on the stock module confirms the message text
(`%s: set enable_edca_params 0 due to not CN build`, `.rodata+0x134ad4`) and the function name
passed with it (`mlme_init_qos_edca_params`, `.rodata+0xd7166`). `annibale` is a Global/HK build
(`ro.boot.hwc=GL`, `ro.miui.region=HK`), i.e. country version != 0, so stock always forces the
flag off there.

The OSS tree has no such gate (no reference to `get_hw_country_version` anywhere — which is
also why the symbol sits in the "stock imports, we do not" list). `patches/annibale/0003` closes
the gap by setting `enable_edca_params = false` unconditionally.

**This is load-bearing on `annibale`, not a no-op.** The device's own
`/vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini:221` ships `gEnableEdcaParams=1` (comment: "Enable
edca parameter for CN"), so without `0003` the OSS build would raise the aggressive EDCA cwmin
values to 2 that stock forces back to the defaults on this `GL`/`HK` build. With `0003` the module
reproduces stock exactly. `bin/region_check.sh` in the bundle snapshots the live value and the
resulting dmesg lines if this ever needs re-checking on a new ROM.

Related, and useful for later tuning: the same ini sets
`gActionOUIDisableAggressiveEDCA=ac853d 00 01 0017f2 07 06010103010000 fe 01`, i.e. the driver
already disables aggressive EDCA for Apple's `00:17:f2` action frames independently of the above.

### 18.5 ABI receipts

`docs/abi-receipts/annibale/baseline_abi_report.json` and `awdl_abi_report.json` hold the full
`verify_ko_abi.py` output. With
`--ignore-missing-stock get_hw_country_version,get_hw_version_platform,nf_register_net_hooks,nf_unregister_net_hooks`
all thirteen checks pass on both variants, including `this_module` 1536 @ offset 24,
`cfg80211_ops` 1032, `wlan_drv_ops` 144/704, `pld_pcie_ops` 168 and zero CFI externals. The
four ignored symbols are the same four the dada port ignores; they are code paths this config
does not compile (hwid is unpublished, the netfilter hook path is OEM-only). Any *other* delta
fails the gate.

### 18.6 What still needs the device

- The shipped bundle (`poco-f8-pro-airdrop/`, §10 model) has never been run on hardware: the
  firmware go/no-go (NDI + monitor vdev concurrency, `00:17:f2` Action and `0x0088` QoS-DATA
  acceptance) is §15.1 and cannot be answered off-device.
- `scripts/collect_annibale_device_info.sh` gathers what is still unknown without releasing root
  reach: the HyperOS 4 focus/Island protocol version, whether `su` survives a killed parent, the
  live `dp_rx_mon_*` path and `soc->rx_pkt_tlv_size` equality (§11.3), plus the stock driver
  hash and resident module set.
- The app is unchanged functionally; it only learned the new module path, the `boot_service`
  flag and a device-name fallback. The control-center tile is added through the existing button,
  not automatically. HyperOS 4 island rendering still has to be
  confirmed on the device (the app reads `notification_focus_protocol` and falls back to a
  standard notification if it is absent).

### 18.7 Stock vermagic does not match the running kernel

The stock module reports a vermagic that does not correspond to the live kernel:

```
stock-artifacts/annibale/ko/qca_cld3_kiwi_v2.ko:  vermagic=6.6.57-android15-8-4k SMP preempt mod_unload modversions aarch64
stock-artifacts/annibale/kernel_banner.txt:       Linux version 6.6.118-android15-8-g0908354dac1b-ab16143355-4k
```

The stock driver demonstrably loads on this ROM, so the device kernel is not enforcing an exact
`UTS_RELEASE` match (Android loads vendor modules through a path that passes
`MODULE_INIT_IGNORE_VERMAGIC`). Two consequences:

- Build against the **live** kernel string, not the stock module's. A module compiled for
  `6.6.57-android15-8-4k` would be relying on the same leniency that gets the stock one loaded;
  matching `uname -r` exactly is the only defensible target. That is what
  `build_annibale_ko.sh` sets via `localversion-android` and what the `--expected-vermagic` gate
  asserts.
- Because vermagic is not a hard gate, it is *not* a substitute for the `Module.symvers` CRC
  check. Modversion CRCs are the thing that actually has to be right, and §18.1 backfills them
  from the stock module's own `__versions` table.

`verify_ko_abi.py` defaults `--expected-vermagic` to the vermagic recorded in
`stock_ko_abi.json`, which is the stock module's string. Running it by hand without the flag
therefore reports a `vermagic_match: false` failure that is *not* a build problem. Always pass
`--expected-vermagic` from `build_annibale_ko.sh`, or copy it out of
`stock_ko_abi.txt`'s `device_vermagic` line.

### 18.8 Bundle receipts

**Superseded — kept as provenance.** These describe the first assemblies, before `owly` was
pinned and before `bin/awdl-snapshot` existed (13 entries). Current bundles have 14 entries; take
the one attached to the newest green `Kernel module (annibale)` run.

| | |
|---|---|
| file | `poco-f8-pro-airdrop-magisk-v2.0.2-OS4.0.6.0-k6.6.118.zip` |
| size | 20 193 847 B |
| sha256 | `9166414b27d5fff073b53a421d1cf7e04b7ce9634338c46b47333bf0d54dc94b` |
| entries | 13 (73 483 098 B uncompressed) |

Per-entry hashes are in the archive's own `SHA256SUMS.txt` and verify clean after extraction.
The kernel module inside is the `0001`+`0002`+`0003` build
(`7fff12732c8dbdca3f0670be19bcd0c07331ade324849fd17585fcb87250a920`, 19 510 920 B), ABI gate
13/13, vermagic `6.6.118-android15-8-g0908354dac1b-ab16143355-4k`.

**These hashes are host-specific.** The module embeds the absolute source paths of the tree it
was compiled in (`__FILE__` in trace strings), so the same sources, config and compiler produce
a different `.ko` from a different checkout directory. The two builds in this repository differ
**only** in `.rodata.str` / `.rodata.str1.1` (+2 205 B path text):

| build host | `.ko` sha256 | size |
|---|---|---|
| authoring sandbox, `/workspace/build/src/wlan` | `7fff12732c8dbdca3f0670be19bcd0c07331ade324849fd17585fcb87250a920` | 19 510 920 B |
| GitHub runner, `.../work/src/wlan-awdl` | `f41b49e105f17ff4169a5d6f63ebe43bca03b81e7d3b22243521ae65de795492` | 19 513 160 B |

Everything that decides whether the module loads — `this_module`, the three `*_ops` struct
sizes, every modversion CRC, CFI externals, vermagic — is identical, and both pass 13/13.
Compare builds by their ABI receipt, not by their file hash.

### `owly` provenance

`bin/owly` is built from source by `scripts/build/build_owly.sh` from **`omdrop-owl` pinned at
`9d4b0fe23ba0625922eb500115093a0d738da749`** with `patches/0003`–`0006` applied. The pin is
enforced (the script fetches the commit and fails if `HEAD` does not match), so a shipped binary
can be rebuilt from a stated revision.

The binary is **not bit-reproducible across hosts**, and that is expected for Rust: paths and
toolchain versions end up in the artifact. Three builds of the same source differ:

| build | size | sha256 |
|---|---|---|
| GitHub runner, rust stable | 12 942 488 B | `3e6aee054732220788def52058537c355e8d18d98f11b9d7dd06ca4d715210b2` |
| authoring sandbox, rustc 1.100.0 | 12 926 744 B | `35ed920e89340f4d0fb89c391a7377d8c4500daa30340c4ac397ab99671fe85d` |
| DarkXonline `v1.9.0` release (earlier, imported) | 12 988 168 B | `c0b106ac64b2efbd0f539017e38badbabf74372870834cfcc7b2621f0456dd39` |

Identify `owly` by *(commit, patch set, rustc version)*, not by hash — the same rule as the `.ko`
in §18.8. An earlier local bundle used the upstream release binary directly because this sandbox
could not fetch rustup; that is history, `build_owly.sh` now works here too.

`bin/owly`, `bin/awdl-snapshot`'s output and the `.ko` are deliberately not committed
(`.gitignore` / repo precedent); `poco-f8-pro-airdrop/bin/` in git holds only the shell
entrypoints.

### 18.9 CI pipeline

`.github/workflows/kernel-module.yml` replays the whole chain on a stock runner, which is what
made this port reproducible in the first place:

1. reclaim disk (the kernel tree plus clang-r510928 need ~20 GB),
2. `annibale_symvers.py`, then assert the generated table is byte-identical to
   `stock-artifacts/annibale/Module.symvers`,
3. `build_owly.sh` (rust stable + `aarch64-unknown-linux-musl`, clang-18),
4. `build_annibale_ko.sh` — baseline + AWDL, 13-check ABI gate per variant,
5. pull the `airdrop-apk` artifact from the newest successful `android-app.yml` run
   (best-effort: the bundle is still produced without it),
6. `package_annibale_bundle.sh`, then re-verify strictly inside the zip: entry modes,
   `sha256sum -c SHA256SUMS.txt`, and the packaged module's vermagic.

It publishes nothing. Artifacts are per-run. A **draft** release is created only on
`workflow_dispatch` with `create_draft_release: true`.

Only `work/toolchains` is cached; the Xiaomi trees are re-cloned because the pinned commits are
cheap compared with a multi-GB cache that would go stale silently.

### 18.10 CI receipts

The pipeline is green end to end on a stock `ubuntu-latest` runner
(`Kernel module (annibale)`, run `47609013588`, dispatch/push on the port branch). Steps that had
to be fixed before it would pass, all of them real bugs in the build path rather than in the port:

1. **`BISON_PKGDATADIR` one level too high.** `+archive/.../common/bison.tar.gz` exports that
   directory's *contents*, so extracting into `common/` put `m4sugar/` at `common/m4sugar/` and
   `olddefconfig` died with `bison: .../common/bison/m4sugar/m4sugar.m4: cannot open`. The
   git-sparse fallback and `build_all.sh` were already correct; only the curl branch was wrong.
2. **MCA Kconfig shim in the wrong tree.** `drivers/power/supply/mca` goes up *five* levels, so it
   resolves to `$WORK_DIR/vendor`, not `$WORK_DIR/src/vendor`. A tree that already had the
   sibling `vendor/` directory resolves by accident, which is why the sandbox build never hit it.
   Now follows the link with `readlink -m`.
3. **`-Werror` in the vendored libbpf.** `tools/lib/bpf/Makefile` pins `override CFLAGS += -Werror`,
   unreachable from the command line, and `prepare` builds `resolve_btfids` against it. Dropped:
   it is a host-side BTF helper, and `llvm-strip` removes BTF from the module anyway.
4. **Transient gitiles 503s.** The four `+archive` fetches now use `--retry-all-errors`.
5. **Toolchain cache never saved.** `actions/cache` only saves on success, so every early failure
   threw away 1.5 GB of clang. Now saved explicitly once the fetch is verifiably complete.
6. **APK silently missing from the bundle.** `APK_PATH` omitted the `work/` segment, and
   `package_annibale_bundle.sh` only *warns* about a missing APK, so a green run shipped a
   12-entry bundle with no companion app. Both the path and a hard assertion in the verification
   step are fixed.

Result of that run (pre-`owly`-pin, 13-entry bundle):

| artifact | sha256 | size |
|---|---|---|
| `qca_cld3_kiwi_v2-baseline.ko` | `180887047b031adb67c1108738805581d5e17f3f4af77912571d161d6f434f3d` | 19 456 488 B |
| `qca_cld3_kiwi_v2-awdl.ko` | `f41b49e105f17ff4169a5d6f63ebe43bca03b81e7d3b22243521ae65de795492` | 19 513 160 B |
| `poco-f8-pro-airdrop-magisk-v2.0.2-OS4.0.6.0-k6.6.118.zip` | `cd57846c896c5289eaabd2daa701727aa306ef098b3699a2166309b4fed129ea` | 13 entries, 73 439 658 B unpacked |

Both variants: `status: PASS`, 13/13. The `.ko` hash reproduced byte-for-byte across two separate
CI runs, so the runner build is deterministic; only the embedded source path makes it differ from
a differently-rooted local build (§18.8).

Because `owly` is compiled from source in CI (`scripts/build/build_owly.sh`), this bundle carries
no external binary provenance, unlike the locally assembled one.

### 18.11 On-device acceptance

`docs/RUNBOOK-ANNIBALE.md` is the procedure to follow on the phone: baseline capture, install, then
gates A (module loads) → B (vdevs up) → C (frames transmit) → D (real transfer) → E (teardown and
rollback), each with expected output and abort criteria. It ships a helper alongside `airdropctl`:

`bin/awdl-snapshot` writes `/sdcard/annibale_awdl_snapshot-<timestamp>.tar.gz` containing the live
`awdl_*` parameters, the vdev state (`ip -d link`, `ip addr`, `iw dev`), a filtered dmesg, the
`airdropctl` state/logs and `config.env` with the MAC redacted. It is read-only and changes
nothing, so it can be run after every gate and the tarballs sent back together with the Step 0
`annibale_collect.tar.gz`. That is enough to diagnose a failure without a second session.

Two things the runbook deliberately does that are worth restating:

- **Gate D starts at `--speed compatible`, not at the shipped default.** The bundle defaults to
  `SPEED_PROFILE=max` (HT MCS-7, A-MSDU=2, `collect_us=1500`) for parity with the dada bundle, but
  the only configuration ever observed completing a real transfer in this project's field notes was
  `awdl_phy=0`, `awdl_rate_mbps=6`. First validation therefore runs the profile that has actually
  been seen to work, and only then steps up through `fast` and `max`, one variable at a time.
- **Gate B is the abort point.** If the firmware will not hold `awdlndi0` + `awdlmon0` alongside
  `wlan0`, no amount of tuning helps and the port needs the NDI-with-firmware-peer design instead
  (§15.1).

### 18.12 Current artifact (pinned `owly`, 14 entries)

Run `47622167935` on `b940608`, after the `owly` pin, the `awdl-snapshot` addition and the
KernelSU-family installer fix:

| artifact | sha256 | size |
|---|---|---|
| `qca_cld3_kiwi_v2-baseline.ko` | `180887047b031adb67c1108738805581d5e17f3f4af77912571d161d6f434f3d` | 19 456 488 B |
| `qca_cld3_kiwi_v2-awdl.ko` | `f41b49e105f17ff4169a5d6f63ebe43bca03b81e7d3b22243521ae65de795492` | 19 513 160 B |
| `poco-f8-pro-airdrop-magisk-v2.0.2-OS4.0.6.0-k6.6.118.zip` | `052c4545ec693483c2c772f6af93a38009ae151dc3eee8eab0274742cc4b8838` | 14 entries, 73 443 090 B |

Both variants `status: PASS`, 13/13. `bin/owly` inside is `3e6aee05…` (12 942 488 B), built by CI
from the pinned commit.

**This is the artifact to ship.** The `.ko` hashes have been stable across every run since
`47609013588`, and the bundled `owly` (`3e6aee05…`) has not moved either — the pin recorded what
CI was already building rather than changing it. Only the zip changes when bundle contents change,
here because the embedded APK is rebuilt per app run.

Verified against the target device (§18.13b): the stock module this was ABI-matched to is the one
actually installed, `modules_disabled=0`, and a KernelSU-family root (SukiSU Nova) is present.

### 18.13 Device baseline (first capture)

From `scripts/collect_annibale_device_info.sh` on the target device. The capture was taken by a
`shell` process rather than root, so `dmesg`, `tainted`, `modinfo` and the stock `.ko` hash came
back empty — the collector now refuses to run unprivileged rather than emit a misleading archive.

**Identity matches the build, exactly.** `uname -a` and `/proc/version` report
`6.6.118-android15-8-g0908354dac1b-ab16143355-4k` with `clang r510928` and the same link timestamp
as `stock-artifacts/annibale/kernel_banner.txt`, and `/proc/config.gz` is **byte-identical** to
`stock-artifacts/annibale/boot_ikconfig.config`
(`9aa0063c296300a886fe13c23b95030212c61587d790424151f1baaa9aa5de9d`). The port was built against
this ROM. Also confirmed: `ro.product.device=annibale`, `ro.product.model=2510DPC44G`,
`annibale_global`, `OS4.0.6.0.XPKMIXM`, SDK 37, `ro.boot.slot_suffix=_b`,
`ro.boot.verifiedbootstate=green`, `ro.boot.flash.locked=1`, `ro.debuggable=0`, SELinux
`Enforcing`.

**Super Island is available.** `notification_focus_protocol=3` is present in
`settings list system`, and SystemUI exposes the
`miui.statusbar.notification.public` provider
(`com.android.systemui/.statusbar.notification.NotificationProviderPublic`). The app reads that
same key via `Settings.System.getInt(..., "notification_focus_protocol", 0)`, so the island path
is applicable on HyperOS 4 / Android 17 rather than falling back to a plain notification. Note
`settings get system notification_focus_protocol` fails with a `cmd: Failure calling service
settings` transaction error while `settings list system` succeeds — the collector uses `list`, and
so does anything else that needs this value.

**All dependencies are resident**, in `(O)` out-of-tree form, including the exporters behind the
two backfilled `hwid` symbols: `hwid 20480 15 qca_cld3_kiwi_v2,…`, `qcom_iommu_util 86016 9
qca_cld3_kiwi_v2,…`, `qcom_va_minidump 24576 6 qca_cld3_kiwi_v2,…`, `sched_walt 618496 13
qca_cld3_kiwi_v2,…`, plus `cfg80211` (shared with `mac80211`), `cnss2`, `cnss_nl`,
`cnss_prealloc`, `cnss_utils`, `ipam`. The stock driver's own list is
`qca_cld3_kiwi_v2 12705792 0 - Live (O)`. So the preflight's module set is correct as written.

**Root survives reparenting**: `su -c id` succeeds from a detached `setsid` sub-shell, so
`airdropd` can be left running after the control shell exits.

### 18.13b Root capture — gate A is unblocked

The second capture ran as root (`su -c`), which settled the two open items and one wrong guess:

- **Stock `.ko` hash matches exactly.**
  `/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko` is
  `09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd` — the same module the 569
  CRCs and the 13-check ABI gate were measured against. The `ro.vendor.build.fingerprint`
  `OS4.0.3.1.XPKMI` vs system `OS4.0.6.0.XPKMIXM` split is therefore cosmetic here: the vendor
  partition carries the right driver. `modinfo` on the device also reports
  `vermagic: 6.6.57-android15-8-4k`, confirming §18.7 against real hardware rather than against a
  copy.
- **Module loading is permitted:** `/proc/sys/kernel/modules_disabled` is `0`, and `insmod`/
  `rmmod` resolve to toybox.
- **A KernelSU-family root is present** — the device runs **SukiSU Nova**, which reports through
  `ksud 3.0.0 (uapi: 6)` and keeps the KernelSU layout `/data/adb/{ksu,lspd,modules,
  modules_update,service.d}`. The earlier "no module manager" reading was the unprivileged
  capture's fault, not the device's, so the normal flash path works and the manual unzip in the
  runbook is only a fallback.

  SukiSU installs a KernelSU-layout module by unpacking the zip and running `customize.sh`
  itself; it never executes `META-INF/com/google/android/update-binary`. That file previously
  demanded `/data/adb/magisk/util_functions.sh` and would have reported "Please install Magisk
  v20.4+" if it were ever reached, so it now detects a KernelSU-family root and points at the
  manager instead. `customize.sh` only needs `ui_print`, `abort`, `set_perm` and
  `set_perm_recursive`, all of which SukiSU provides, and it already prefers
  `/data/adb/ksu/bin` for the `airdropctl` shim, which is on `PATH` for root shells.
- **The stock driver already carries the primitives the AWDL patches need.** `strings` on the
  stock `.ko` finds `wlan_mon_drv_ops`, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` and
  `send_set_mac_addr_rx_filter_cmd_tlv`, and no `awdl` symbol at all — the expected split: the
  monitor datapath and the HW-ACK MAC filter exist in the vendor HAL, AWDL itself is ours.

`/proc/sys/kernel/tainted` reads `5632` = `0x1600`, i.e. `O` (out-of-tree module) + `C` (staging
driver loaded) + `W` (a `WARN` has already fired on this device at some point). Notably **not** `E`
(unsigned module), so nothing unsigned had been loaded before the capture.

Still open by design: `rx_pkt_tlv_size` (§11.3) needs `awdlmon0` up, so it can only be read after
Gate B. `dmesg` is now readable but a long-uptime tail is almost entirely wake-on-WLAN chatter;
the collector captures the boot head separately for that reason.

**Ini values worth knowing for later tuning** (from `kiwi_v2/WCNSS_qcom_cfg.ini`):
`gEnableEdcaParams=1` (§18.4b), `gChannelBondingMode5GHz=1`, `gEnable2x2=1`, `gVhtRxMCS=2`,
`gVhtTxMCS=2`, `gActionOUIDisableAggressiveEDCA` listing Apple's `0017f2` OUI. The vendor tree
also carries `peach`, `peach_v2`, `qca6750` and `wcn7750` config directories alongside `kiwi_v2`,
which is why the config namespace is per-chip and `annibale` must use `kiwi_v2`.

### 18.14 On-device result: Gates A and B pass (2026-12-06)

First hardware run, on the device whose baseline is §18.13b. **The premises this port rests on
hold.** Module staged in `/data/adb/modules_update/` (SukiSU Nova, `"update": "true"`), payload
byte-identical to the CI artifact (`awdl.ko` 19 513 160, `owly` 12 942 488).

**Gate A — the ABI is right.** `preflight` passed all six checks, then:

```
Loaded /data/adb/modules_update/poco-f8-pro-airdrop/qca_cld3_kiwi_v2-awdl.ko in RAM (stock /vendor untouched)
qca_cld3_kiwi_v2 12230656 0 - Live 0x0000000000000000 (O)
```

No `err -13`, no `disagrees about version of symbol`, no kCFI trap, and `wlan0` came back. This is
the decisive check on the whole `Module.symvers` exercise: an unsigned, out-of-tree, CFI-enabled
module loaded on a locked-bootloader device running `MODULE_SIG_PROTECT=y`, so all 569 modversion
CRCs matched and `wiphy_register` accepted `cfg80211_ops` at 1032 bytes. Loaded size 12 230 656 vs
the stock module's 12 705 792 is expected — different build, not a mismatch.

**Gate B — the firmware does concurrent AWDL.** `airdropctl up send-only` with
`--speed compatible`:

```
enabled=1 mon=awdlmon0 up=1 mon_vdev=3 ndi_vdev=2 freq=2437 mac=02:17:f2:60:00:02
tx_acc=275 tx_sub=275 tx_cmp=275 tx_drop=0 tx_pend=0 tx_amsdu=0 tx_st=0 rx_flt=1/1(1)

35: wlan0:     <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 link/ether 3a:f8:bc:5f:d9:7f
38: awdlndi0:  <BROADCAST,MULTICAST>             mtu 1500 link/ether 02:17:f2:60:80:02
39: awdlmon0:  <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 8192 link/ieee802.11/radiotap 02:17:f2:60:00:02
40: awdl0:     <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1450 link/ether 02:17:f2:60:00:02

ping 1.1.1.1: 10 packets transmitted, 10 received, 0% packet loss
```

Read that as four independent confirmations:

1. **Monitor + NDI vdevs coexist** (`mon_vdev=3`, `ndi_vdev=2`) on `kiwi_v2`. This was §15.1 risk 1,
   the one thing no amount of symbol analysis could answer, and it is now answered yes.
2. **The HW MAC-address RX filter was accepted** (`rx_flt=1/1(1)`), i.e. the
   `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` path the patches rely on works against this firmware
   (§18.13b found the primitive in the stock driver; this is it executing).
3. **AWDL action frames actually transmit**: `tx_cmp=275` with `tx_drop=0`. The bridge is driving
   the `00:17:f2` TX bypass, not just building vdevs.
4. **`wlan0` is untouched** — 0% ping loss with both AWDL vdevs live, so normal traffic and AWDL
   genuinely coexist.

Two details worth recording so they are not later mistaken for faults:

- `awdlndi0` is administratively **DOWN** and that is correct. `airdropctl` deliberately raises only
  `awdlmon0` (RX capture) and the `awdl0` TAP; the NDI vdev exists in firmware for the TX bypass and
  is not a netdev carrying IP. Its MAC (`…:80:02`) is driver-assigned and distinct from the AWDL
  address.
- `tx_amsdu=0` under `--speed compatible` is expected by design, not a stall.

**Still unproven: an actual transfer (Gate D).** Gates A and B were blocking questions; Gate D is
the one that decides whether the thing is useful, and it also exercises the monitor RX path that
§11.3 (`rx_pkt_tlv_size`) can break silently.

### 18.15 On-device result: Gate D passes — a real AirDrop transfer (2026-12-06)

Same session as §18.14. After the module was made visible at the canonical path
(`/data/adb/modules/poco-f8-pro-airdrop`), receiving was armed and an **iPad (`Kipper iPad`,
`72:31:04:21:af:72`, AirDrop "Everyone") sent a real file to the phone**:

```
$ airdropctl up ask
  ... "receive_running":true,"daemon_running":true,"discoverable":true,"mode":"ask"

$ airdropctl browse 30
  "trying AWDL peer 72:31:04:21:af:72"
  "940c9143647d   \"Kipper iPad\" ([fe80::7031:4ff:fe21:af72%40]:8770)"

$ airdropctl accept
  {"ok":true,"answer":"y"}

$ ls -l /sdcard/Download/AirDrop/
  -rw-rw---- 1 u0_a315 media_rw 356333 2026-12-06 15:59 IMG_1807.PNG
  bf01d8a86355e8fa74c50e080717bdae7817efd99a97ad095e4cb0901a6fa25e  IMG_1807.PNG
```

Content verified by the operator as correct. AWDL counters over the session:
`tx_acc=4430 tx_sub=4430 tx_cmp=4429 tx_drop=0 tx_pend=1 rx_flt=1/1(1)`.

Why this settles more than "a file arrived":

- **`awdl_tx_stats` stays at zero drops** across ~4400 transmitted frames, so the `00:17:f2`
  action-frame bypass and `0x0088` QoS-data path are both being driven cleanly by this firmware.
- **The peer was reached over `awdl0`** — the mDNS/`owly` peer line resolves to
  `[fe80::7031:4ff:fe21:af72%40]:8770`, where interface index `40` is `awdl0` from §18.14. Discovery,
  the TAP, and the port-8770 handling are all working on this device.
- **§11.3 (`rx_pkt_tlv_size`) is cleared.** That was the one risk flagged as *silent*: the data
  arrives through the monitor path (`awdlmon0` → `owly standalone` → `awdl0` TAP), so an
  `rx_pkt_tlv_size` / `rx_mon_pkt_tlv_size` mismatch would have produced captured frames that never
  reassemble into a usable packet. The file arrived intact, so the size assumption holds for this
  build.

**Status: the port works on hardware.** Gates A, B and D pass; Gate C is demonstrated by the
counters. Gate E (teardown, 10-cycle repeat, stock rollback) and any throughput measurement are the
remaining items — see `docs/RUNBOOK-ANNIBALE.md`.

Not yet exercised on-device: the HyperOS Super Island card for a real transfer (§18.13 confirmed the
protocol setting exists; the transfer above was driven from the CLI), and the app's own Start/Accept
UI.

### 18.16 Duplicate "POCO F8 Pro" on Apple devices, and the flags/0007 correction (2026-12-06)

After a few `down`/`up` cycles the iPad listed **two** entries with the same name. Both were ours,
and the cause is in `owly`, not in the ROM or the driver:

```
receiving as "POCO F8 Pro" (6ae1be9fd847) on [fe80::17:f2ff:fe60:2]:8771, flags 0x89
receiving as "POCO F8 Pro" (2b52786814d2) on [fe80::17:f2ff:fe60:2]:8771, flags 0x89
```

- **New instance every start.** `run_receiver` minted `random_service_id()` per process
  (`owly-cli/src/airdrop.rs`), so each restart advertised a fresh `_airdrop._tcp` instance and a
  fresh `owly-<id>` host.
- **The old one never says goodbye.** The goodbye is the last thing the announce task does
  (`driver/mdns.rs`, `socket.send_to(&service.goodbye(), group)`), reached only when the
  `Registration` handle drops (`_stop: oneshot::Sender<()>`). `airdropctl` stops the receiver by
  killing the pid, which never unwinds, so no goodbye reaches the air and Apple keeps the record
  until TTL expiry. Tapping the ghost fails; only the newest answers.

Port `8771` is not a leak: `RECEIVE_PORT` is 8771 by design, and the `:8770` seen in an earlier
`browse` line was the peer's port.

**Fix — `patches/0009-owly-stable-mdns-instance.patch`.** The instance name is derived from the
AWDL interface MAC (`/sys/class/net/<iface>/address`, falling back to the interface-id octets of
the link-local address), so a restart re-announces the same identity instead of adding a second
one. The sender path keeps `random_service_id()`, which is correct for a transient advert.

The rebuilt binary was compared against the shipped one before replacing it — same size class,
identical presence of every probed marker (`withdrawn`, `asking`, no `rx_status`/`tx_status`), and
the `.ko` is untouched (`f41b49e1…`).

Two earlier claims did **not** survive this check:

| Claim | Reality |
|---|---|
| owly advertises `flags 0x3f9` with `SupportsIris` / `SupportsAssetBundle` | Advertises `RECEIVER_FLAGS = 0x089`. Grepping `patches/` and the whole owly tree for `3f9`, `SupportsIris`, `AssetBundle`, `PFMedia` finds nothing, and neither the dada nor the annibale `airdropctl` passes `--flags`. An Apple device will not offer an inbound `.pvt` bundle. |
| `patches/0007` / `0008` implement progress and relaxed rate limits | No build script applies them. `build_owly.sh` applies `0003`–`0006` only. `airdropd` *reads* `rx_status.tsv` and never writes it, and the shipped binary contains no `rx_status.tsv` string, so that file has no producer: the rich progress path is inert and the transfer itself is unaffected. |

Both are left as-is deliberately: wiring `0007`/`0008` in would change the daemon a real transfer
has already been validated against, which is out of scope for a minimal change.

### 18.17 2.0.2 verified on hardware, and the VPN trap (2026-12-08)

Re-ran the upgrade path end to end on the phone after the 2.0.1 installer regression (§18.16
covered the mDNS ghosts, not the installer). Sequence and result:

| Check | Result |
|---|---|
| Installer wrote the shim without clobbering the CLI | pass — `/data/adb/ksu/bin/airdropctl` is a 408 B regular file; the live CLI is the real 39 984 B script |
| `airdropctl status` returns | pass — JSON, no hang |
| Gate A (`preflight`, `load`) | pass |
| `up ask` | pass — `mon=awdlmon0 up=1 mon_vdev=3 ndi_vdev=2 freq=2437` |
| Instance id stable across `down`/`up` | **pass** — `receiving as "POCO F8 Pro" (0217f2600002)` both times (0009 works) |
| Real transfer after the `owly` swap | **pass** — file sent, received intact |

Two diagnostics from this round are worth keeping, because both look like a dead port:

**A VPN silently kills discovery.** With Tailscale active the iPad reported "no people found
nearby" and `browse` timed out, *while* `awdl_status` showed `tx_acc` climbing (4329 → 4534 in
8 s, `tx_drop=0`) and `standalone.log` kept listing both AWDL peers at −35 / −54 dBm. That
split is the signature: AWDL peer discovery happens at the monitor/radiotap layer, below the IP
stack, so it survives; mDNS is an ordinary UDP socket to `224.0.0.251` and gets pulled into the
VPN's default route. `seen by` stayed at 0 the whole time. Turning Tailscale off fixed it with
nothing else changed.

**Two AWDL peers is normal.** This session saw `62:bc:87:32:bd:20` (advertising a UUID name) and
`5e:ee:cb:bf:3d:72` (nameless), neither matching the `72:31:04:21:af:72` from §18.15 — Apple
rotates the AWDL MAC per session, so a changed MAC is not evidence of a different device.

A MAC-swap A/B (`set-config --mac …03`) was also run to test the stale-cache theory; the iPad
still saw nothing, which cleared 0009 of suspicion before the VPN cause was found.

### 18.18 Gate E passes on 2.0.4: teardown and rollback (2026-12-08)

The rollback path matters more than the transfer on a locked-bootloader device, because it is the
only way back to stock without touching a partition. Verified on hardware:

```
$ airdropctl down      -> enabled=0 mon=none up=0 mon_vdev=-1 ndi_vdev=-1
$ airdropctl unload    -> "Stock Wi-Fi driver restored"
$ airdropctl status    -> driver_loaded:false
$ cat /sys/module/qca_cld3_kiwi_v2/parameters/awdl_status
cat: /sys/module/qca_cld3_kiwi_v2/parameters/awdl_status: No such file or directory
$ ping -c 5 1.1.1.1    -> replies
```

The `awdl_*` parameters only exist in the patched build, so their disappearance is positive evidence
that the **stock** `/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko` is resident — not merely that a
module is missing. Wi-Fi stays functional across the swap.

Ten `down`/`up` cycles leave the vdev ids unchanged:

```
$ for i in $(seq 1 10); do airdropctl down; airdropctl up ask; done
$ grep -o 'mon_vdev=[0-9-]* ndi_vdev=[0-9-]*' .../parameters/awdl_status
mon_vdev=3 ndi_vdev=2
```

No leak: the ids are reused every cycle instead of climbing. Combined with 0009's stable mDNS
instance, ten restarts also leave **one** AirDrop entry on an Apple device rather than one ghost per
restart, which is what 2.0.1 did.

The same run incidentally confirmed the duplicate VPN warning: cycle 1 printed it twice (driver not
yet loaded, so both `radio_up` and `cmd_load` → `preflight` warned) and cycles 2-10 printed it once.

Residual risk after this: none identified in teardown. The open items are discovery reliability
(§18.17) and the untested app/Super Island path.

### 18.19 Why outbound discovery needed Wi-Fi off (2026-12-08)

The last open defect was one-directional: iPad -> phone worked every time, phone -> iPad needed `browse`
to get lucky. On hardware the variable turned out to be the **station association itself**:

| Condition | `browse` success |
|---|---|
| Wi-Fi associated, VPN on | ~hit or miss |
| Wi-Fi associated, VPN off | hit or miss |
| **Wi-Fi down, VPN off** | **100%** (3 s window is already enough) |

Mechanism, consistent with everything observed earlier: the peer's mDNS *queries* reach us (they are
sent liberally, and `seen by [fe80::...%120]:59272` shows an ephemeral source port - a legacy unicast
query we answer), so the iPad always discovered us. Its *announcements* are narrow timed bursts, and
while the monitor vdev shares the radio with an associated station they are missed. Disassociate and
the monitor owns the radio.

Hence 2.0.6 pauses Wi-Fi for the search window (`browse`, and `send` when it must resolve a name) and
restores it afterwards via `trap`, so an interrupt cannot leave the radio down. `--search-wifi-off 0`
opts out. Receiving is untouched: it works with Wi-Fi and a VPN up, and the VPN warning now only
appears on the search path.

Practical consequence for the CLI: **every** `send` pauses Wi-Fi, `--mac` included. 2.0.6 initially
paused only for a name search and `--mac` was reported failing with an associated station, which
means the send handshake and the transfer need the monitor to hear the peer just as much as the
search does. Only receiving tolerates Wi-Fi and a VPN.

### 18.20 Receiving Ask, Wi-Fi discipline and a per-session AWDL MAC (2026-12-09)

Three findings from app-only testing, all fixed in 2.0.8.

**`rx_status.tsv` has no writer, so an incoming offer never reached the app.** The shipped `owly` is
built with patches `0003`-`0006`, `0009` and `0010`; `0007` — the one that emits the progress TSVs —
is not applied by any build script. `airdropd`'s whole receive path (`asking` -> `pending.txt` ->
`ACTION_INCOMING_REQUEST` -> island Accept/Decline, then `transfer` -> `done` -> History) is driven
by that file, so it was all inert and an iPad offer sat at `accept? [y/N]` on the receive FIFO with
no way to answer it from the GUI. `airdropctl accept` worked only because it writes `y` there.

The daemon now follows `receive.log`, where the *unpatched* `owly` does print the offer:

```
"Kipper iPad" ("iPad") wants to send:
  "IMG_1807.PNG" public.png 356333 bytes
accept? [y/N]
```

`check_rx_log()` takes the newest `wants to send:` block, sums the announced `N bytes` sizes, writes
`pending.txt` (in Ask mode only — `airdropctl accept` needs it and it is what `status.pending_request`
reports), and broadcasts `ACTION_INCOMING_REQUEST`. `AirDropIsland.showAsk` already built the
notification **and** the HyperOS focus/island entry with Decline/Accept buttons, so the island needed
no change at all. Completion is the download directory settling — no `.owly-staging-*` left and an
unchanged file set and size for 2 s — which then broadcasts `done` and finally populates History.
This is log inference, deliberately conservative: it prefers a late `done` to a wrong one.

**Progress is the staging directory, not a guess.** `Staging::new` creates `.owly-staging-<rand>`
*inside* the download dir and `write()` appends to a real file, so `stat` on the files in it is a live
byte count. `rxlog_progress()` sums them, divides by the announced total from the offer block, clamps
to 99 % until the rename lands, and broadcasts at most one update a second on a changed percentage.
Verified against a fake staging directory: `0 -> 9 -> 29 -> 62 -> 97 %` then `done 100 %`, and in Ask
mode zero progress broadcasts before the offer is answered.

**Wi-Fi was turned back on even when the user had it off.** `cmd_load` ended in an unconditional
`svc wifi enable`, so enabling AirDrop on a phone with Wi-Fi off switched the radio *on* — the
opposite of what a switch labelled "AirDrop" should do. Every path now shares one rule
(`wifi_remember_state` / `wifi_on`): we only re-enable a radio we disabled ourselves, and unknown
state counts as "off". The search pause also became nest-safe with a depth counter, because a scan
inside a send previously reset the flag and could leave the station on afterwards.

**Random AWDL MAC is now opt-in.** `--random-mac 1` writes a fresh locally-administered `02:` address
to `awdl_mac` on every enable; `0001` uses `hdd_awdl_mac_addr` only for the AWDL/NDI interfaces, the
monitor and the RX filter, so `wlan0`'s station MAC is untouched. It is off by default. Because the
MAC is then no longer a stable identity, `0009` moved the mDNS instance id to `OWLY_MDNS_ID` — one id
persisted in `/data/adb/poco-f8-pro-airdrop/mdns_id` and reused forever — otherwise randomising the
MAC would have resurrected the ghost "POCO F8 Pro" entries that patch was written to kill.
`cargo check -p owly-cli` passes on the amended patch against the pinned `9d4b0fe`.

### 18.21 Two ways Ask mode lost the offer (2026-12-09)

On hardware: the iPad said "share declined" and the island never appeared. Both halves were real
defects, not one.

**The daemon that was running was not the daemon that was installed.** `start_daemon()` bailed out
whenever `airdropd.pid` was alive, and neither `down`/`up` nor `cmd_stop` ever stopped the daemon —
only a reboot did. So flashing an update on a booted phone left the **previous** `airdropd` in RAM
with its previous behaviour. 2.0.8 added offer detection to `bin/airdropd`; a phone that reflashed
without rebooting kept running the 2.0.7 daemon, which has no detection at all — no `pending.txt`,
no `ACTION_INCOMING_REQUEST`, no island card, nothing to tap. `start_daemon` now stamps the size and
mtime of the binary it launched (`$RUN_DIR/airdropd.stamp`) and restarts the daemon when the file on
disk no longer matches. `status` also reports `"module_version"` and the daemon logs its version at
start, so "which code is live" stops being a guess.

**owly declines after 15 s.** `run_receiver` in the *unpatched* CLI is:

```rust
eprint!("accept? [y/N] ");
// ASK-2: the receiver declines by itself after 15 s.
let answer = tokio::time::timeout(Duration::from_secs(15), stdin.next_line()).await;
match answer {
    Ok(Ok(Some(line))) if line.trim().eq_ignore_ascii_case("y") => request.accept(),
    Ok(_) => request.decline(),          // any non-"y", including EOF
    Err(_) => eprintln!("\ntimed out"),  // declines the connection by dropping it
}
```

either branch ends the offer, and the sender sees "declined". Fifteen seconds to notice a
notification, unlock and tap is not a human window — and the Android island card is posted with
`setTimeoutAfter(120_000)`, so the two ends disagreed by design. `0011-owly-ask-timeout.patch` lifts
it to 120 s (`ASK_TIMEOUT_SECS`), matching the card. `airdropd` additionally watches for the
`timed out` line: if the offer is still pending it clears `pending.txt`, broadcasts `declined` and
logs `offer from '<sender>' expired unanswered; owly declined it`, so a prompt nobody saw is at least
visible afterwards instead of leaving an Accept button that answers into a closed FIFO.

Recovery without a new build: `kill $(cat /data/local/tmp/awdl/airdropd.pid)` and toggle AirDrop —
`start_daemon` then launches the binary that is actually installed. Confirmed by the daemon's start
line, which now carries the module version.

### 18.22 "Looking for device…" forever, and why the app sent to a stale address (2026-12-20)

Reported after 2.0.11: phone -> iPad leaves the card on "Looking for device…" and the file never
arrives, while iPad -> phone is fine.

Two independent defects, both on the send path only:

1. **The card had no data source.** `check_tx_status` reads `tx_status.tsv`, whose only writer in the
   tree was `cancel-send`; the real writer, `patches/0007`, is applied by no build script and does not
   apply any more either (`git apply --check` at the pin conflicts in `owly-cli/src/airdrop.rs` after
   0003–0006/0009–0011). Fixed in 2.0.12 by parsing `send.log`, which `owly send` was already writing:
   `looking for …`, `sending to "iPad" at …`, `accepted`, `\rN / M bytes`, `delivered`/`declined`/`failed: …`.

2. **The app never searched.** `AirDropController` preferred `--mac` over `--to` whenever the peer list
   had a MAC, and `owly send --mac <mac>` does not look for anything: it derives a link-local address
   from the MAC and knocks it for the whole window

   ```rust
   Some(mac) => {
       let addr = SocketAddrV6::new(parse_mac(&mac)?.link_local(), AIRDROP_PORT, ...);
       let receiver = knock(&sender, addr, Duration::from_secs(seconds)).await?...
   ```

   Apple devices randomise their AWDL address between sessions, and `peers.txt` outlives a session, so
   the address being knocked can belong to nobody. The CLI never had this problem because it was always
   invoked with `--to`. Evidence for the ordering, from §18.19: `browse` finds the peer 100 % of the time
   with the station down, and `browse` is what `--to` uses.

   Fixed in 2.0.13: the app passes **both** selectors, name first, and `airdropctl` retries by MAC only
   if the name search fails *and* the failure looks like a name mismatch (`"iPad" answered, not
   "Kipper iPad"` / `no such receiver found`). Sending both is free: the retry is skipped on any other
   failure, so a genuine transfer error is not retried against a second address.

Two supporting changes: the default search window was 5 s (`SEARCH_SECONDS`), which is shorter than a
fixed-channel AWDL search plus a receiver that opens its port late, so it is now 15 s with the cap
raised from 30 s to 60 s, and the app asks for 30 s explicitly. And the send parser now recognises
`Error: …`, `"X" answered, not "Y"` and `didn't open its port`, so a failed search reaches the card as a
reason instead of freezing at "Looking for device…" until the service gives up.

Diagnosis on the device, without a new build — `send.log` survives:

```sh
su -c "tail -c 400 /data/local/tmp/awdl/send.log"
# looking for "iPad" for 30 s...        -> search ran, peer never answered
# trying AWDL peer aa:bb:cc:dd:ee:ff    -> --mac path, no search at all
# sending to "iPad" at fe80::...        -> peer found; anything after this is transport
# Error: no such receiver found         -> name no longer matches; retry by MAC applies
```
