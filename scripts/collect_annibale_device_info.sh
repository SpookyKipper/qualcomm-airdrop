#!/system/bin/sh
# READ-ONLY recon collector for the POCO F8 Pro (annibale) AWDL port.
# It only READS from the device and writes into /sdcard/annibale_collect/.
# Nothing is flashed, loaded, unloaded or modified.
#
# It answers the open items that cannot be closed from the build host
# (docs/PORT-ANNIBALE.md section 14):
#   6. HyperOS 4 Super Island protocol version advertised by SystemUI
#   7. whether root survives killing the exploit / terminal process
#   8. which monitor path the DP stack selects at runtime
#  11.3 rx_pkt_tlv_size vs rx_mon_pkt_tlv_size equality
#
# Usage (from PC, phone connected with USB debugging):
#   adb push collect_annibale_device_info.sh /data/local/tmp/
#   adb shell su -c "sh /data/local/tmp/collect_annibale_device_info.sh"
#   adb pull /sdcard/annibale_collect.tar.gz
#
# Without root the interesting files are unreadable and every section comes out empty
# rather than wrong-looking: dmesg is restricted, /data/adb and /vendor_dlkm/*.ko are not
# readable, and settings get is denied. Refuse to produce a misleading archive.
if [ "$(id -u 2>/dev/null)" != "0" ]; then
  echo "ERROR: this must run as root." >&2
  echo "  adb shell su -c 'sh /data/local/tmp/collect_annibale_device_info.sh'" >&2
  echo "Running as shell yields empty dmesg / stock_ko_sha256 / tainted files." >&2
  exit 1
fi

OUT=/sdcard/annibale_collect
rm -rf "$OUT" /sdcard/annibale_collect.tar.gz
mkdir -p "$OUT/modules" "$OUT/wifi_cfg" "$OUT/island" "$OUT/awdl"

echo "[1/7] Build / kernel identity"
{
  echo "== uname -a";            uname -a
  echo "== /proc/version";       cat /proc/version
  echo "== getenforce";          getenforce
  for p in ro.product.device ro.product.vendor.device ro.product.model \
           ro.product.name ro.build.fingerprint ro.vendor.build.fingerprint \
           ro.build.version.incremental ro.build.version.sdk \
           ro.build.version.security_patch ro.vendor.build.security_patch \
           ro.boot.slot_suffix ro.boot.hwc ro.boot.hwversion ro.miui.region \
           ro.boot.verifiedbootstate ro.boot.flash.locked ro.debuggable; do
    echo "$p=$(getprop $p)"
  done
  echo "== root manager"
  ksud -V 2>/dev/null; ksud debug version 2>/dev/null
  magisk -V 2>/dev/null && echo "(magisk present)"
  ls -la /data/adb/ 2>/dev/null
  ls -la /data/adb/modules/ 2>/dev/null
  echo "== modules_disabled"
  cat /proc/sys/kernel/modules_disabled 2>/dev/null
  echo "== insmod/rmmod present"
  ls -la /system/bin/insmod /system/bin/rmmod /system/bin/dmesg 2>/dev/null
} > "$OUT/info.txt" 2>&1

echo "[2/7] Kernel config, resident modules and stock driver identity"
cat /proc/config.gz > "$OUT/config.gz" 2>/dev/null
cat /proc/modules   > "$OUT/proc_modules.txt" 2>/dev/null
cat /proc/sys/kernel/tainted > "$OUT/tainted.txt" 2>&1
for m in cfg80211 cnss2 cnss_nl cnss_prealloc cnss_utils hwid ipam \
         qcom_iommu_util qcom_va_minidump sched_walt qca_cld3_kiwi_v2; do
  if [ -d "/sys/module/$m" ]; then
    echo "$m present"
  else
    echo "$m MISSING"
  fi
done > "$OUT/resident_modules.txt" 2>&1
STOCK_KO=/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko
{
  ls -l "$STOCK_KO" 2>&1
  if [ -r "$STOCK_KO" ]; then
    sha256sum "$STOCK_KO" 2>&1
    echo "== expected by the bundle: 09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd"
  else
    echo "UNREADABLE: $STOCK_KO (needs root)"
  fi
} > "$OUT/stock_ko_sha256.txt" 2>&1
modinfo "$STOCK_KO" > "$OUT/stock_ko_modinfo.txt" 2>&1
# The first lines of the ring are the boot sequence that actually identifies the firmware;
# after a few hours of uptime the tail is nothing but wake-on-WLAN chatter, which is what the
# first real capture returned. Keep both, and filter the noise out of the recent window.
dmesg | head -n 3000 > "$OUT/dmesg_boot.txt" 2>&1
dmesg \
  | grep -iE 'wlan|cnss|qca_cld|hdd|kiwi|icnss|wcn|module' \
  | grep -vE 'pmo_core_enable_wow_in_fw|wake_event_packet|Host wakeup indication|WLAN triggered wakeup' \
  | tail -n 1500 > "$OUT/dmesg_wlan.txt" 2>&1

echo "[3/7] Wi-Fi driver and dependency modules (.ko)"
for d in /vendor_dlkm/lib/modules /vendor/lib/modules /system_dlkm/lib/modules /odm/lib/modules; do
  [ -d "$d" ] || continue
  tag=$(echo "$d" | tr '/' '_')
  ls -la "$d" > "$OUT/modules/ls${tag}.txt" 2>&1
  for f in modules.dep modules.load modules.alias modules.softdep modules.blocklist modules.options; do
    [ -f "$d/$f" ] && cp "$d/$f" "$OUT/modules/${f}${tag}"
  done
done
cp /vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini "$OUT/wifi_cfg/kiwi_v2.ini" 2>&1
grep -iE '^(gEnableEdcaParams|gEdca|gActionOUIDisableAggressiveEDCA|gChannelBonding|gEnable2x2|gEnableVht|gVht|gEnable11)' \
  /vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini > "$OUT/wifi_cfg/ini_tuning.txt" 2>&1
ls -la /vendor/etc/wifi/ > "$OUT/wifi_cfg/wifi_etc_ls.txt" 2>&1
ls -la /vendor/firmware_mnt/image/kiwi/ > "$OUT/wifi_cfg/firmware_kiwi_ls.txt" 2>&1

echo "[4/7] HyperOS Super Island / focus notification protocol"
{
  echo "== notification_focus_protocol"
  settings get system notification_focus_protocol 2>/dev/null
  settings get secure notification_focus_protocol 2>/dev/null
  echo "== focus related settings"
  settings list system 2>/dev/null | grep -i focus
  settings list secure 2>/dev/null | grep -i focus
  echo "== SystemUI focus providers"
  dumpsys activity providers 2>/dev/null | grep -iE 'miui.statusbar.notification|focus' | head -n 40
  echo "== miui focus packages"
  pm list packages 2>/dev/null | grep -iE 'miui|xiaomi|systemui' | head -n 40
  echo "== hyperos version"
  getprop ro.mi.os.version.name
  getprop ro.mi.os.version.incremental
  getprop ro.miui.ui.version.name
} > "$OUT/island/island_protocol.txt" 2>&1

echo "[5/7] AWDL-capability markers in the stock driver (strings)"
if [ -f /vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko ]; then
  strings /vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko 2>/dev/null \
    | grep -iE 'awdl|wlan_mon_drv_ops|WMI_VDEV_ADD_MAC_ADDR_TO_RX_FILTER|send_set_mac_addr_rx_filter_cmd_tlv' \
    | sort -u | head -n 200 > "$OUT/awdl/stock_driver_markers.txt"
fi
{
  echo "== target type / hal"
  for f in /sys/module/qca_cld3_kiwi_v2/parameters/*; do
    [ -e "$f" ] || continue
    echo "$(basename "$f")=$(cat "$f" 2>/dev/null)"
  done
  echo "== dp monitor hints"
  dmesg | grep -iE 'dp_mon|dp_rx_mon|rx_pkt_tlv|mon_pkt_tlv|restitch' | tail -n 200
} > "$OUT/awdl/runtime_monitor_hints.txt" 2>&1

echo "[6/7] Root persistence probe (does su survive the parent shell?)"
{
  echo "== su in a detached subshell"
  sh -c 'su -c "id" </dev/null >/dev/null 2>&1 && echo "OK: su reachable from detached sh" || echo "FAIL: su not reachable"'
  echo "== su from a backgrounded, reparented process"
  ( setsid sh -c 'sleep 2; su -c "id" >/dev/null 2>&1 && echo ok-detached || echo fail-detached' \
      > /data/local/tmp/annibale_root_probe.txt 2>&1 & ) 2>/dev/null
  sleep 5
  cat /data/local/tmp/annibale_root_probe.txt 2>/dev/null
  rm -f /data/local/tmp/annibale_root_probe.txt
} > "$OUT/root_persistence.txt" 2>&1

echo "[7/7] Packaging"
cd /sdcard && tar -czf /sdcard/annibale_collect.tar.gz annibale_collect 2>/dev/null
ls -lh /sdcard/annibale_collect.tar.gz
echo "Done. Pull with: adb pull /sdcard/annibale_collect.tar.gz"
