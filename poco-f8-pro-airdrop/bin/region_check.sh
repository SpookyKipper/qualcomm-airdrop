#!/system/bin/sh
# Read-only snapshot of Wi-Fi region / band / regulatory state for POCO F8 Pro (annibale).
# Run once on the stock driver and once with the AWDL driver loaded, then diff the two
# files. Nothing is changed by this script.
#
#   su -c "sh /data/adb/modules/poco-f8-pro-airdrop/bin/region_check.sh stock"
#   su -c "airdropctl load && airdropctl start ask"
#   su -c "sh /data/adb/modules/poco-f8-pro-airdrop/bin/region_check.sh awdl"
#   diff /sdcard/region_stock.txt /sdcard/region_awdl.txt
#
# The device is a Global/HK build (ro.boot.hwc=GL, ro.miui.region=HK). Xiaomi's stock
# driver applies region-dependent behaviour that the OSS wlan tree does not, most
# visibly the CN-only EDCA parameter sets (see patches/annibale/0003).
L="${1:-stock}"
O="/sdcard/region_$L.txt"
{
  echo "== driver"
  grep '^qca_cld3_kiwi_v2 ' /proc/modules
  echo "== awdl params"
  for f in /sys/module/qca_cld3_kiwi_v2/parameters/awdl_*; do
    [ -e "$f" ] && echo "$(basename "$f")=$(cat "$f" 2>/dev/null)"
  done
  echo "== props"
  for p in ro.boot.hwc ro.boot.hwversion ro.boot.hwlevel ro.boot.product.hardware.sku \
           ro.miui.region ro.product.name ro.build.version.incremental; do
    echo "$p=$(getprop "$p")"
  done
  echo "== country code"
  cmd wifi get-country-code 2>&1
  echo "== band support"
  dumpsys wifi 2>/dev/null | grep -iE '6ghz|60ghz|is5ghz|is24ghz|band.*support|supportedbands' | sort -u | head -20
  echo "== interfaces"
  for i in wlan0 wlan1 wlan2 awdlmon0 awdl0; do
    [ -d "/sys/class/net/$i" ] && ip -o link show "$i" 2>/dev/null | sed 's/^/  /'
  done
  echo "== driver log (region / EDCA decisions appear right after the driver loads)"
  dmesg 2>/dev/null | grep -iE 'BandCapability|not CN build|support 6ghz|country|regdom|edca|wmm' \
    | sed 's/^\[[^]]*\] //' | sort -u | tail -30
} > "$O" 2>&1
echo "saved $O"
