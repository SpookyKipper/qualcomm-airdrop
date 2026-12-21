#!/usr/bin/env bash
# Build & ABI-verify qca_cld3_kiwi_v2-baseline.ko and qca_cld3_kiwi_v2-awdl.ko
# for the POCO F8 Pro (annibale, OS4.0.6.0.XPKMIXM, kernel 6.6.118, kiwi_v2 5.2.1.119O).
#
# Sources are the Xiaomi OSS branches named in docs/PORT-ANNIBALE.md section 3, not CLO
# guesses. Module.symvers is assembled from stock-artifacts/annibale/ before compiling and
# must pass the 569-symbol gate; a build against an unverified symvers table only fails
# later, at insmod, with "disagrees about version of symbol".
set -euo pipefail

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
WORK_DIR="${WORK_DIR:-/root/annibale-airdrop-build/work}"
OUT_DIR="${OUT_DIR:-$WORK_DIR/out}"
STOCK_DIR="$REPO_ROOT/stock-artifacts/annibale"
JOBS="${JOBS:-$(nproc)}"
EXPECTED_VERMAGIC="6.6.118-android15-8-g0908354dac1b-ab16143355-4k SMP preempt mod_unload modversions aarch64"
# Symbols the stock module imports but this build does not reference: the hwid exports
# (unpublished Xiaomi driver, not in the OSS tree) and the netfilter hook registration
# used only by the OEM NAT-offload path. Same four as the dada port.
IGNORE_MISSING_STOCK="${IGNORE_MISSING_STOCK:-get_hw_country_version,get_hw_version_platform,nf_register_net_hooks,nf_unregister_net_hooks}"
LOCALVERSION_ANDROID="-android15-8-g0908354dac1b-ab16143355-4k"
WLAN_BRANCH="annibale-w-oss"
WLAN_COMMIT="55250c04057d25d3939ae8334cca6908cde01832"
KERNEL_BRANCH="annibale-w-oss"
KERNEL_COMMIT="f66f8c8bcbe38044fab61d44ea7f7c224f82b3ea"

mkdir -p "$WORK_DIR/src" "$WORK_DIR/toolchains" "$WORK_DIR/kbuild-out" "$OUT_DIR"

# 1. Toolchain: AOSP clang-r510928 (the exact compiler named in the device kernel banner).
CLANG_DIR="$WORK_DIR/toolchains/clang-r510928"
BT_DIR="$WORK_DIR/toolchains/build-tools"
PBT_DIR="$WORK_DIR/toolchains/plat-build-tools"

fetch_git_sparse() {
  local url="$1" ref="$2" dst="$3" path="$4"
  if [[ ! -x "$dst/$path/bin/clang" ]] && [[ ! -x "$dst/$path/bin/bison" ]]; then
    rm -rf "$dst.tmp"
    git clone --depth 1 --filter=blob:none --sparse --branch "$ref" "$url" "$dst.tmp"
    git -C "$dst.tmp" sparse-checkout set "$path"
    mkdir -p "$dst"
    mv "$dst.tmp/$path" "$dst/$path"
    [[ -f "$dst.tmp/Android.bp" ]] && mv "$dst.tmp/Android.bp" "$dst/Android.bp"
    rm -rf "$dst.tmp"
  fi
}

if [[ ! -x "$CLANG_DIR/bin/clang" ]]; then
  echo "[1/7] Fetching AOSP clang-r510928..."
  mkdir -p "$CLANG_DIR"
  if command -v curl >/dev/null 2>&1; then
    curl -fSL --retry 6 --retry-delay 10 --retry-all-errors "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/main-kernel-build-2024/clang-r510928.tar.gz" \
      | tar -xz -C "$CLANG_DIR"
  else
    fetch_git_sparse "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86" \
      "main-kernel-build-2024" "$WORK_DIR/toolchains/clang-prebuilts" "clang-r510928"
    rm -rf "$CLANG_DIR"
    mv "$WORK_DIR/toolchains/clang-prebuilts/clang-r510928" "$CLANG_DIR"
  fi
fi

if [[ ! -d "$BT_DIR/include" ]]; then
  echo "[1b] Fetching kernel build-tools..."
  if command -v curl >/dev/null 2>&1; then
    mkdir -p "$BT_DIR"
    curl -fSL --retry 6 --retry-delay 10 --retry-all-errors "https://android.googlesource.com/kernel/prebuilts/build-tools/+archive/refs/heads/main/linux-x86.tar.gz" \
      | tar -xz -C "$BT_DIR"
  else
    fetch_git_sparse "https://android.googlesource.com/kernel/prebuilts/build-tools" "main" "$BT_DIR.repo" "linux-x86"
    mkdir -p "$BT_DIR"
    mv "$BT_DIR.repo/linux-x86/." "$BT_DIR/"
    rm -rf "$BT_DIR.repo"
  fi
fi

if [[ ! -x "$PBT_DIR/linux-x86/bin/bison" ]]; then
  echo "[1c] Fetching platform build-tools (bison/flex/m4/bc)..."
  if command -v curl >/dev/null 2>&1; then
    # Both URLs export a directory, so the tarball holds that directory's contents.
    # linux-x86/ is wanted flat, but common/bison/ has to keep its name: bison resolves
    # $BISON_PKGDATADIR/m4sugar/m4sugar.m4.
    mkdir -p "$PBT_DIR/linux-x86" "$PBT_DIR/common/bison"
    curl -fSL --retry 6 --retry-delay 10 --retry-all-errors "https://android.googlesource.com/platform/prebuilts/build-tools/+archive/refs/heads/main-kernel-build-2024/linux-x86.tar.gz" \
      | tar -xz -C "$PBT_DIR/linux-x86"
    curl -fSL --retry 6 --retry-delay 10 --retry-all-errors "https://android.googlesource.com/platform/prebuilts/build-tools/+archive/refs/heads/main-kernel-build-2024/common/bison.tar.gz" \
      | tar -xz -C "$PBT_DIR/common/bison"
  else
    fetch_git_sparse "https://android.googlesource.com/platform/prebuilts/build-tools" "main-kernel-build-2024" "$PBT_DIR.repo" "linux-x86"
    mkdir -p "$PBT_DIR"
    mv "$PBT_DIR.repo/linux-x86" "$PBT_DIR/linux-x86"
    git -C "$PBT_DIR.repo" sparse-checkout add common
    mv "$PBT_DIR.repo/common" "$PBT_DIR/common"
    rm -rf "$PBT_DIR.repo"
  fi
fi

if [[ ! -f "$PBT_DIR/common/bison/m4sugar/m4sugar.m4" ]]; then
  echo "ERROR: bison data dir incomplete at $PBT_DIR/common/bison (need m4sugar/m4sugar.m4)" >&2
  exit 1
fi

export PATH="$WORK_DIR/toolchains/bin:$CLANG_DIR/bin:$PBT_DIR/linux-x86/bin:$BT_DIR/bin:$PATH"
export LD_LIBRARY_PATH="$BT_DIR/lib64:$PBT_DIR/linux-x86/lib64:${LD_LIBRARY_PATH:-}"
export BISON_PKGDATADIR="$PBT_DIR/common/bison"
export M4="$PBT_DIR/linux-x86/bin/m4"
mkdir -p "$WORK_DIR/toolchains/bin"
[[ -x "$PBT_DIR/linux-x86/bin/gavinhoward-bc" ]] && ln -sf "$PBT_DIR/linux-x86/bin/gavinhoward-bc" "$WORK_DIR/toolchains/bin/bc"

CC="$CLANG_DIR/bin/clang"

# 2. Sources: the exact Xiaomi trees the stock .ko was built from.
clone_pinned() {
  local url="$1" branch="$2" commit="$3" dst="$4"
  if [[ ! -d "$dst/.git" ]]; then
    echo "Cloning $url @ $branch -> $dst"
    git clone --depth 1 --branch "$branch" --single-branch "$url" "$dst"
  fi
  local have
  have="$(git -C "$dst" rev-parse HEAD)"
  if [[ "$have" != "$commit" ]]; then
    echo "WARNING: $dst is at $have, expected $commit" >&2
  fi
}

echo "[2/7] Cloning Xiaomi wlan + kernel @ $WLAN_BRANCH / $KERNEL_BRANCH..."
clone_pinned "https://github.com/MiCode/vendor_qcom_opensource_wlan" "$WLAN_BRANCH" "$WLAN_COMMIT" "$WORK_DIR/src/wlan"
clone_pinned "https://github.com/MiCode/Xiaomi_Kernel_OpenSource" "$KERNEL_BRANCH" "$KERNEL_COMMIT" "$WORK_DIR/src/kernel-msm"

if [[ ! -d "$WORK_DIR/src/dataipa/.git" ]]; then
  echo "Cloning CLO dataipa @ LA.VENDOR.15.4.0.r1-15500-pakala.0..."
  git clone --depth 1 --branch LA.VENDOR.15.4.0.r1-15500-pakala.0 \
    "https://git.codelinaro.org/clo/la/platform/vendor/opensource/dataipa.git" \
    "$WORK_DIR/src/dataipa"
fi
DATAIPA_INC="$WORK_DIR/src/dataipa/drivers/platform/msm/include"

ln -sfn ../qca-wifi-host-cmn "$WORK_DIR/src/wlan/qcacld-3.0/cmn"
ln -sfn ../fw-api "$WORK_DIR/src/wlan/qcacld-3.0/api"

# 3. Xiaomi's OSS tree references unpublished sibling trees through symlinks. Provide
#    empty shims so kconfig parses; neither the MCA charger nor hwid is part of this module.
KROOT="$WORK_DIR/src/kernel-msm"
#    drivers/power/supply/mca -> ../../../../../vendor/xiaomi/proprietary/mca/driver/mca
#    resolves five levels up, i.e. "$WORK_DIR/vendor", not "$WORK_DIR/src/vendor". Follow
#    the link rather than restating its depth, so a different tree layout still works.
MCA_DIR="$(readlink -m "$KROOT/drivers/power/supply/mca")"
mkdir -p "$MCA_DIR" "$(dirname "$(dirname "$MCA_DIR")")/include/mca" \
         "$WORK_DIR/src/qcom/opensource/devicetree/bindings"
printf '# Placeholder: unpublished Xiaomi MCA driver (no CONFIG symbol).\n' > "$MCA_DIR/Kconfig"
printf '# Nothing to build here.\n' > "$MCA_DIR/Makefile"
if [[ ! -f "$KROOT/drivers/misc/hwid/Kconfig" ]]; then
  mkdir -p "$KROOT/drivers/misc/hwid"
  printf '# Placeholder: Xiaomi hwid ships as a Kleaf ddk_module (no CONFIG symbol).\n' \
    > "$KROOT/drivers/misc/hwid/Kconfig"
  printf '# Nothing to build here.\n' > "$KROOT/drivers/misc/hwid/Makefile"
fi

# resolve_btfids vendors libbpf, and tools/lib/bpf/Makefile pins -Werror with `override`,
# so it cannot be relaxed from the command line. Some host toolchains report
# -Wincompatible-pointer-types-discards-qualifiers for libbpf.c's `next_path = strchr(...)`,
# which then aborts `prepare`. This is a host-side BTF helper: the target objects, their CRCs
# and the resulting .ko are unaffected, and llvm-strip drops BTF from the module anyway.
if grep -q '^override CFLAGS += -Werror -Wall' "$KROOT/tools/lib/bpf/Makefile"; then
  sed -i 's|^override CFLAGS += -Werror -Wall|override CFLAGS += -Wall|' \
    "$KROOT/tools/lib/bpf/Makefile"
fi

# 4. Kernel output tree pinned to the device's own IKCONFIG + Xiaomi perf fragments.
echo "[3/7] Preparing kbuild-out for 6.6.118-android15-8..."
sed -i 's|^SUBLEVEL = .*|SUBLEVEL = 118|' "$KROOT/Makefile"

KBUILD_OUT="$WORK_DIR/kbuild-out"
cp "$STOCK_DIR/boot_ikconfig.config" "$KBUILD_OUT/.config"
cat "$KROOT/arch/arm64/configs/vendor/sun_perf.config" \
    "$KROOT/arch/arm64/configs/vendor/annibale_perf.config" >> "$KBUILD_OUT/.config"

sed -i 's|^CONFIG_LOCALVERSION_AUTO=y|# CONFIG_LOCALVERSION_AUTO is not set|' "$KBUILD_OUT/.config"
sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=""|' "$KBUILD_OUT/.config"
sed -i 's|^CONFIG_MODULE_SIG_ALL=y|# CONFIG_MODULE_SIG_ALL is not set|' "$KBUILD_OUT/.config"
sed -i 's|^CONFIG_UNUSED_KSYMS_WHITELIST=.*|CONFIG_UNUSED_KSYMS_WHITELIST=""|' "$KBUILD_OUT/.config"
sed -i 's|^CONFIG_TRIM_UNUSED_KSYMS=y|# CONFIG_TRIM_UNUSED_KSYMS is not set|' "$KBUILD_OUT/.config"
if ! command -v pahole >/dev/null 2>&1; then
  sed -i 's|^CONFIG_DEBUG_INFO_BTF_MODULES=y|# CONFIG_DEBUG_INFO_BTF_MODULES is not set|' "$KBUILD_OUT/.config"
fi
printf '%s\n' "$LOCALVERSION_ANDROID" > "$KBUILD_OUT/localversion-android"

MAKE_COMMON=(-C "$KROOT" O="$KBUILD_OUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION=""
  HOSTCC="$CC" HOSTCFLAGS="-I$BT_DIR/include"
  HOSTLDFLAGS="-L$BT_DIR/lib64 -Wl,-rpath,$BT_DIR/lib64")

make "${MAKE_COMMON[@]}" olddefconfig

echo "[4/7] Building kernel prepare + scripts..."
make -k "${MAKE_COMMON[@]}" -j"$JOBS" prepare scripts

# `prepare scripts` does not emit scripts/module.lds here, and without it
# Makefile.modfinal fails with "No rule to make target ... <module>.ko".
"$CC" -E -P -D__KERNEL__ -D__ASSEMBLY__ -DLINKER_SCRIPT \
  -I"$KROOT/arch/arm64/include" -I"$KBUILD_OUT/arch/arm64/include/generated" \
  -I"$KROOT/include" -I"$KBUILD_OUT/include" \
  -include "$KROOT/include/linux/kconfig.h" \
  "$KROOT/scripts/module.lds.S" \
  -o "$KBUILD_OUT/scripts/module.lds"

# 5. Module.symvers: vmlinux CRCs from boot_a.img kallsyms + vendor .ko CRCs, gated on
#    the 569 stock modversions before a single source file is compiled.
echo "[5/7] Assembling Module.symvers (569-symbol gate)..."
python3 "$REPO_ROOT/scripts/build/annibale_symvers.py" \
  --stock-dir "$STOCK_DIR" \
  --out "$STOCK_DIR/Module.symvers" \
  --json "$STOCK_DIR/Module.json"
cp "$STOCK_DIR/Module.symvers" "$KBUILD_OUT/Module.symvers"

build_variant() {
  local name="$1" src_root="$2" out_ko="$3" out_report="$4"
  echo "=== Building $name ==="
  python3 "$REPO_ROOT/scripts/build/gen_ddk_kbuild.py" \
    --qcacld-dir "$src_root/qcacld-3.0" \
    --kernel-src "$KROOT" \
    --kernel-out "$KBUILD_OUT" \
    --wlan-platform-inc "$WORK_DIR/src/wlan/platform/inc" \
    --dataipa-inc "$DATAIPA_INC" \
    --kernelversion "6.6.118" \
    --target sun \
    --variant gki \
    --chipset kiwi-v2 \
    --disable-panic-on-bug

  make "${MAKE_COMMON[@]}" M="$src_root/qcacld-3.0" KBUILD_MODPOST_WARN=0 -j"$JOBS" modules

  "$CLANG_DIR/bin/llvm-strip" --strip-debug \
    -o "$out_ko" "$src_root/qcacld-3.0/qca_cld3_kiwi_v2.ko"

  python3 "$REPO_ROOT/scripts/build/verify_ko_abi.py" \
    "$out_ko" \
    --stock-json "$STOCK_DIR/stock_ko_abi.json" \
    --symvers "$STOCK_DIR/Module.symvers" \
    --expected-name "qca_cld3_kiwi_v2" \
    --expected-vermagic "$EXPECTED_VERMAGIC" \
    --ignore-missing-stock "$IGNORE_MISSING_STOCK" \
    --out "$out_report"
}

if [[ "${BUILD_BASELINE:-1}" == "1" ]]; then
  echo "[6/7] Gate 1 baseline build (control)..."
  build_variant baseline "$WORK_DIR/src/wlan" \
    "$OUT_DIR/qca_cld3_kiwi_v2-baseline.ko" \
    "$OUT_DIR/baseline_abi_report.json"
fi

if [[ "${BUILD_AWDL:-1}" == "1" ]]; then
  echo "[7/7] Gate 2 AWDL patched build..."
  AWDL_SRC="$WORK_DIR/src/wlan-awdl"
  rm -rf "$AWDL_SRC"
  cp -a "$WORK_DIR/src/wlan" "$AWDL_SRC"
  sed -i 's/\r$//' "$REPO_ROOT/patches/annibale/0001-qcacld-3.0-kiwi-concurrent-awdl.patch" \
    "$REPO_ROOT/patches/annibale/0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch" \
    "$REPO_ROOT/patches/annibale/0003-qcacld-3.0-kiwi-global-edca-params.patch"
  git -C "$AWDL_SRC" apply "$REPO_ROOT/patches/annibale/0001-qcacld-3.0-kiwi-concurrent-awdl.patch"
  git -C "$AWDL_SRC" apply "$REPO_ROOT/patches/annibale/0002-qca-wifi-host-cmn-kiwi-awdl-mon-coexist-5.2.1.119O.patch"
  git -C "$AWDL_SRC" apply "$REPO_ROOT/patches/annibale/0003-qcacld-3.0-kiwi-global-edca-params.patch"
  build_variant awdl "$AWDL_SRC" \
    "$OUT_DIR/qca_cld3_kiwi_v2-awdl.ko" \
    "$OUT_DIR/awdl_abi_report.json"
fi

echo "=== KERNEL MODULE BUILD COMPLETE ==="
ls -lh "$OUT_DIR"/*.ko
