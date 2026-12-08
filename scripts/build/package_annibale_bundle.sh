#!/usr/bin/env bash
# Assemble the POCO F8 Pro (annibale) Native AirDrop bundle: a flashable
# KernelSU / Magisk zip plus the companion APK, using prebuilt artifacts from build-out/.
# Zero edits to /vendor, /vendor_dlkm, or /boot.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MOD_SRC="$REPO_ROOT/poco-f8-pro-airdrop"
BUILD_OUT="${BUILD_OUT:-$REPO_ROOT/build-out}"

KO_PATH="${KO_PATH:-$BUILD_OUT/qca_cld3_kiwi_v2-awdl.ko}"
OWLY_PATH="${OWLY_PATH:-$BUILD_OUT/owly-aarch64-musl}"
APK_PATH="${APK_PATH:-$BUILD_OUT/poco-f8-pro-airdrop.apk}"

VERSION="$(grep -E '^version=' "$MOD_SRC/module.prop" | head -n1 | cut -d= -f2)"
if [[ -z "$VERSION" ]]; then
  echo "ERROR: $MOD_SRC/module.prop has no version= line (empty or truncated file)" >&2
  exit 1
fi
OUT_ZIP="${OUT_ZIP:-$BUILD_OUT/poco-f8-pro-airdrop-magisk-v${VERSION}.zip}"

if [[ ! -f "$KO_PATH" ]]; then
  echo "ERROR: Missing patched AWDL kernel module: $KO_PATH" >&2
  exit 1
fi
if [[ ! -f "$OWLY_PATH" ]]; then
  echo "ERROR: Missing static ARM64 owly binary: $OWLY_PATH" >&2
  exit 1
fi
if [[ ! -f "$APK_PATH" ]]; then
  echo "WARNING: Companion APK not found at $APK_PATH; packaging without it" >&2
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/poco-f8-pro-airdrop.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -a "$MOD_SRC/." "$STAGE_DIR/"
mkdir -p "$STAGE_DIR/bin"
cp "$KO_PATH" "$STAGE_DIR/qca_cld3_kiwi_v2-awdl.ko"
cp "$OWLY_PATH" "$STAGE_DIR/bin/owly"
if [[ -f "$APK_PATH" ]]; then
  cp "$APK_PATH" "$STAGE_DIR/poco-f8-pro-airdrop.apk"
fi

chmod 0755 \
  "$STAGE_DIR/META-INF/com/google/android/update-binary" \
  "$STAGE_DIR/customize.sh" \
  "$STAGE_DIR/uninstall.sh" \
  "$STAGE_DIR/bin/owly" \
  "$STAGE_DIR/bin/airdropctl" \
  "$STAGE_DIR/bin/airdropd" \
  "$STAGE_DIR/bin/region_check.sh" \
  "$STAGE_DIR/bin/awdl-snapshot"
chmod 0644 \
  "$STAGE_DIR/META-INF/com/google/android/updater-script" \
  "$STAGE_DIR/module.prop" \
  "$STAGE_DIR/sepolicy.rule" \
  "$STAGE_DIR/qca_cld3_kiwi_v2-awdl.ko"

(
  cd "$STAGE_DIR"
  sha256sum qca_cld3_kiwi_v2-awdl.ko bin/owly bin/airdropctl bin/airdropd \
    bin/region_check.sh bin/awdl-snapshot sepolicy.rule > SHA256SUMS.txt
  if [ -f poco-f8-pro-airdrop.apk ]; then
    sha256sum poco-f8-pro-airdrop.apk >> SHA256SUMS.txt
  fi
)
chmod 0644 "$STAGE_DIR/SHA256SUMS.txt"

mkdir -p "$(dirname "$OUT_ZIP")"
rm -f "$OUT_ZIP"

python3 - "$STAGE_DIR" "$OUT_ZIP" <<'PY'
import os
import stat
import sys
import zipfile

stage_dir, out_zip = sys.argv[1], sys.argv[2]

entries = []
for root, dirs, files in os.walk(stage_dir):
    dirs.sort()
    files.sort()
    for name in files:
        full = os.path.join(root, name)
        rel = os.path.relpath(full, stage_dir).replace(os.sep, "/")
        entries.append((full, rel))

with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
    for full, rel in entries:
        st = os.stat(full)
        mode = stat.S_IMODE(st.st_mode)
        zi = zipfile.ZipInfo(rel, date_time=(2026, 11, 28, 0, 0, 0))
        zi.create_system = 3
        zi.external_attr = (stat.S_IFREG | mode) << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(full, "rb") as fh:
            zf.writestr(zi, fh.read())

print(f"Packaged {len(entries)} files -> {out_zip}")
PY

sha256sum "$OUT_ZIP"
ls -lh "$OUT_ZIP"

if [[ -f "$APK_PATH" ]]; then
  if [[ "$APK_PATH" != "$BUILD_OUT/poco-f8-pro-airdrop.apk" ]]; then
    cp "$APK_PATH" "$BUILD_OUT/poco-f8-pro-airdrop.apk"
  fi
  sha256sum "$BUILD_OUT/poco-f8-pro-airdrop.apk"
fi
