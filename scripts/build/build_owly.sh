#!/usr/bin/env bash
# Reproducible static ARM64 (aarch64-unknown-linux-musl) build for owly / owlyd / omdrop-owl.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK_DIR="${WORK_DIR:-$PWD/work}"
OUT_DIR="${OUT_DIR:-$WORK_DIR/out}"
OMDROP_OWL_URL="${OMDROP_OWL_URL:-https://github.com/t4t5/omdrop-owl.git}"
# Pinned so a shipped owly can be rebuilt from a stated revision. Bumping this is a
# deliberate act: re-check that all seven patches below still apply at the new commit.
OMDROP_OWL_COMMIT="${OMDROP_OWL_COMMIT:-9d4b0fe23ba0625922eb500115093a0d738da749}"

mkdir -p "$WORK_DIR/src" "$WORK_DIR/toolchains/rustup" "$WORK_DIR/toolchains/cargo" "$OUT_DIR"

export RUSTUP_HOME="$WORK_DIR/toolchains/rustup"
export CARGO_HOME="$WORK_DIR/toolchains/cargo"
export PATH="$CARGO_HOME/bin:$PATH"

if [[ ! -x "$CARGO_HOME/bin/cargo" ]]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
    | sh -s -- -y --no-modify-path --default-toolchain stable --target aarch64-unknown-linux-musl
fi
rustup target add aarch64-unknown-linux-musl >/dev/null 2>&1 || true

SRC_DIR="$WORK_DIR/src/omdrop-owl"
if [[ ! -d "$SRC_DIR/.git" ]]; then
  git clone --depth 1 "$OMDROP_OWL_URL" "$SRC_DIR"
fi
# Tolerate an upstream default branch that has moved past the pin: fetch the commit
# directly when the shallow clone does not already contain it.
if ! git -C "$SRC_DIR" cat-file -e "$OMDROP_OWL_COMMIT^{commit}" 2>/dev/null; then
  git -C "$SRC_DIR" fetch --depth 1 origin "$OMDROP_OWL_COMMIT"
fi
git -C "$SRC_DIR" checkout --detach "$OMDROP_OWL_COMMIT"
git -C "$SRC_DIR" reset --hard "$OMDROP_OWL_COMMIT"
git -C "$SRC_DIR" clean -fd
if [[ "$(git -C "$SRC_DIR" rev-parse HEAD)" != "$OMDROP_OWL_COMMIT" ]]; then
  echo "ERROR: omdrop-owl is not at $OMDROP_OWL_COMMIT" >&2
  exit 1
fi
echo "omdrop-owl pinned at $OMDROP_OWL_COMMIT"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0003-omdrop-owl-musl-renameat2.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0004-omdrop-owl-android-standalone.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0005-owly-mdns-periodic-reannounce.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0006-owly-upload-speed-watchdog.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0009-owly-stable-mdns-instance.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0010-owly-mdns-bind-to-interface.patch"
git -C "$SRC_DIR" apply "$REPO_ROOT/patches/0011-owly-ask-timeout.patch"

CLANG_BIN="${CLANG_BIN:-$(command -v clang-18 || command -v clang)}"
AR_BIN="${AR_BIN:-$(command -v llvm-ar-18 || command -v llvm-ar)}"

cd "$SRC_DIR"
CC_aarch64_unknown_linux_musl="$CLANG_BIN" \
CFLAGS_aarch64_unknown_linux_musl="--target=aarch64-unknown-linux-musl" \
AR_aarch64_unknown_linux_musl="$AR_BIN" \
CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_RUSTFLAGS="-C linker=rust-lld -C linker-flavor=ld.lld -C target-feature=+crt-static -C link-self-contained=yes" \
  cargo build --release --target aarch64-unknown-linux-musl -p owly-cli -p owlyd -p omdrop-owl

for bin in owly owlyd omdrop-owl; do
  cp "target/aarch64-unknown-linux-musl/release/$bin" "$OUT_DIR/$bin-aarch64-musl"
done
ls -lh "$OUT_DIR"/*-aarch64-musl
