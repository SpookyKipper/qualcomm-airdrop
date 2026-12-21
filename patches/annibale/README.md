# annibale (POCO F8 Pro) patch set

Applied in this order by `scripts/build/build_annibale_ko.sh` to the pinned
`MiCode/vendor_qcom_opensource_wlan` `annibale-w-oss` tree:

| Patch | Target | Content |
|---|---|---|
| `0001-qcacld-3.0-kiwi-concurrent-awdl.patch` | `qcacld-3.0/` | Concurrent NDI + monitor vdevs, raw `00:17:f2` Action / `0x0088` QoS-Data TX bypass, `WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER_CMDID` RX filter, `awdl_*` sysfs tunables. Same SoC-level patch as the Razr/Xiaomi 15 ports, re-cut for this tree. |
| `0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch` | `qca-wifi-host-cmn/` | Monitor-mode coexistence for `5.2.1.119O`. Keeps the `NO_RX_PKT_HDR_TLV` restitch guard (the symbol *is* defined for this build) and accepts `TARGET_TYPE_KIWI` (31) alongside `TARGET_TYPE_PEACH` (37). |
| `0003-qcacld-3.0-kiwi-global-edca-params.patch` | `qcacld-3.0/` | Forces `enable_edca_params = false`, matching what Xiaomi's stock driver does on non-CN builds (`get_hw_country_version != 0`). The published OSS tree has no such gate, so without this the module would apply the CN-only EDCA parameter sets from `WCNSS_qcom_cfg.ini` on a Global/HK device. |

`0001`/`0002` apply with zero fuzz on `55250c04057d25d3939ae8334cca6908cde01832`; `0003` is three
lines and touches only `components/mlme/core/src/wlan_mlme_main.c`.
