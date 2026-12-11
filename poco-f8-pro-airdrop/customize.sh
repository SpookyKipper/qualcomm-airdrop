#!/system/bin/sh
# KernelSU / Magisk module installer - POCO F8 Pro (annibale) Native AirDrop (RAM-only)
SKIPUNZIP=0

STOCK_KO="/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko"
STOCK_KO_SHA256="09624e34971205a162756615e7d632b73ff53eec7209f87160c7471dad9a70fd"

ui_print "*************************************************"
ui_print " POCO F8 Pro (annibale) - Native AirDrop (AWDL / owly)"
ui_print " Target: OS4.0.6.0.XPKMIXM / kernel 6.6.118"
ui_print " RAM-only: zero /vendor or /boot edits"
ui_print "*************************************************"

DEV="$(getprop ro.product.device 2>/dev/null)"
if [ "$DEV" != "annibale" ]; then
  abort "! This module is only for POCO F8 Pro (annibale). Detected: '$DEV'"
fi

KVER="$(cut -d' ' -f3 /proc/version 2>/dev/null)"
ui_print "- Kernel: $KVER"
case "$KVER" in
  6.6.118*) ;;
  *) abort "! Kernel must be 6.6.118 (found '$KVER')" ;;
esac

if [ ! -f "$STOCK_KO" ]; then
  abort "! Stock Wi-Fi driver not found at $STOCK_KO"
fi
if [ "$(sha256sum "$STOCK_KO" | cut -d' ' -f1)" != "$STOCK_KO_SHA256" ]; then
  abort "! Stock Wi-Fi driver differs from OS4.0.6.0.XPKMIXM - this build would not match. Aborting."
fi
ui_print "- Stock Wi-Fi driver matches OS4.0.6.0 (ABI-verified)"

for f in qca_cld3_kiwi_v2-awdl.ko bin/owly bin/airdropctl bin/airdropd bin/region_check.sh bin/awdl-snapshot SHA256SUMS.txt; do
  [ -f "$MODPATH/$f" ] || abort "! Missing $f in module zip"
done

ui_print "- Verifying module file checksums"
while read -r want file; do
  [ -z "$file" ] && continue
  got="$(sha256sum "$MODPATH/$file" 2>/dev/null | cut -d' ' -f1)"
  [ "$got" = "$want" ] || abort "! Checksum mismatch for $file (corrupt download?)"
done < "$MODPATH/SHA256SUMS.txt"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/bin/owly" 0 0 0755
set_perm "$MODPATH/bin/airdropctl" 0 0 0755
set_perm "$MODPATH/bin/airdropd" 0 0 0755
set_perm "$MODPATH/bin/region_check.sh" 0 0 0755
set_perm "$MODPATH/bin/awdl-snapshot" 0 0 0755

LIVE_CTL="/data/adb/modules/poco-f8-pro-airdrop/bin/airdropctl"
if [ -f "$LIVE_CTL" ] && ! cmp -s "$MODPATH/bin/airdropctl" "$LIVE_CTL"; then
  cp -f "$MODPATH/bin/airdropctl" "$LIVE_CTL"
  chmod 0755 "$LIVE_CTL"
  ui_print "- Repaired the live airdropctl (an earlier installer had overwritten it)"
fi

SHIM_DIR=""
if [ -d /data/adb/ksu/bin ]; then
  SHIM_DIR="/data/adb/ksu/bin"
elif [ -d /data/adb/ap/bin ]; then
  SHIM_DIR="/data/adb/ap/bin"
fi
if [ -n "$SHIM_DIR" ]; then
  # 2.0.0 installed this path as a symlink into the module tree. Writing through it
  # would overwrite bin/airdropctl with this shim and leave it exec'ing itself.
  rm -f "$SHIM_DIR/airdropctl"
  cat > "$SHIM_DIR/airdropctl" <<'EOF'
#!/system/bin/sh
me="$(readlink -f "$0" 2>/dev/null || echo "$0")"
for c in /data/adb/modules/poco-f8-pro-airdrop/bin/airdropctl \
         /data/adb/modules_update/poco-f8-pro-airdrop/bin/airdropctl; do
  [ -x "$c" ] || continue
  [ "$(readlink -f "$c" 2>/dev/null || echo "$c")" = "$me" ] && continue
  exec "$c" "$@"
done
echo "airdropctl: module not found (reboot, or reinstall the module)" >&2
exit 127
EOF
  set_perm "$SHIM_DIR/airdropctl" 0 0 0755
  ui_print "- CLI installed: $SHIM_DIR/airdropctl"
else
  mkdir -p "$MODPATH/system/bin"
  cat > "$MODPATH/system/bin/airdropctl" <<'EOF'
#!/system/bin/sh
me="$(readlink -f "$0" 2>/dev/null || echo "$0")"
for c in /data/adb/modules/poco-f8-pro-airdrop/bin/airdropctl \
         /data/adb/modules_update/poco-f8-pro-airdrop/bin/airdropctl; do
  [ -x "$c" ] || continue
  [ "$(readlink -f "$c" 2>/dev/null || echo "$c")" = "$me" ] && continue
  exec "$c" "$@"
done
echo "airdropctl: module not found (reboot, or reinstall the module)" >&2
exit 127
EOF
  set_perm_recursive "$MODPATH/system" 0 0 0755 0755
  ui_print "- CLI wrapper installed: /system/bin/airdropctl"
fi

mkdir -p /data/adb/poco-f8-pro-airdrop
chmod 0700 /data/adb/poco-f8-pro-airdrop
sed -i -e "s/^AUTO_START=.*/AUTO_START='0'/" /data/adb/poco-f8-pro-airdrop/config.env 2>/dev/null || true

# 2.0.11 renamed the package to com.spookysrv.annibale_airdrop. The old id cannot be
# upgraded in place (different package, not just a different signer), and leaving it
# installed means a second AirDrop app keeps a QS tile and a notification listener
# registered. Remove it once, visibly.
if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] \
   && pm path com.th0rgal.razrairdrop >/dev/null 2>&1; then
  ui_print "- Removing the pre-2.0.11 app (com.th0rgal.razrairdrop)"
  pm uninstall com.th0rgal.razrairdrop >/dev/null 2>&1 || true
fi

rm -f /data/adb/poco-f8-pro-airdrop/.apk_installed
if [ -f "$MODPATH/poco-f8-pro-airdrop.apk" ] && [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
  ui_print "- Installing companion app..."
  out="$(pm install -r "$MODPATH/poco-f8-pro-airdrop.apk" 2>&1)"
  case "$out" in
    *Success*)
      ui_print "- Companion app installed/updated"
      touch /data/adb/poco-f8-pro-airdrop/.apk_installed
      ;;
    *UPDATE_INCOMPATIBLE*|*signatures*)
      ui_print "- Old app has a different signature: replacing it"
      pm uninstall com.spookysrv.annibale_airdrop >/dev/null 2>&1
      if pm install "$MODPATH/poco-f8-pro-airdrop.apk" 2>&1 | grep -q Success; then
        ui_print "- Companion app installed"
        touch /data/adb/poco-f8-pro-airdrop/.apk_installed
      else
        ui_print "- Companion app install deferred to next boot"
      fi
      ;;
    *)
      ui_print "- Companion app install deferred to next boot"
      ;;
  esac
fi

ui_print "- Installed. There is no boot service on this device: the stock Wi-Fi driver"
ui_print "  stays in place until you personally start AirDrop after gaining root."
ui_print "- The module is only staged until the next reboot. Before that it lives in"
ui_print "  /data/adb/modules_update/poco-f8-pro-airdrop and SukiSU has not moved it"
ui_print "  into /data/adb/modules/poco-f8-pro-airdrop yet. Both the app and the CLI"
ui_print "  handle this: they fall back to the staged copy, so AirDrop works right now"
ui_print "  and does not require a reboot first."
ui_print "- Grant root to the 'AirDrop' app in SukiSU (or your KernelSU-family manager)."
ui_print "- Terminal CLI (as root): su -c 'airdropctl status' (or 'airdropctl help')"
ui_print "- Reboot at any time to go back to a 100% stock Wi-Fi driver."
