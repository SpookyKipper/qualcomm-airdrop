#!/usr/bin/env bash
# Sign an APK with APK Signature Scheme v3.2 - the hybrid post-quantum scheme.
#
# v3.2 carries exactly two signers in one signature block (0x70e1c89f): one
# classical (RSA / ECDSA) and one PQC (ML-DSA-65 or ML-DSA-87). Devices older
# than the first v3.2-capable platform ignore the block and keep verifying the
# v3.0 / v3.1 block, which this script also emits, so the APK stays installable
# everywhere. Gradle/AGP cannot produce a v3.2 block at all, which is why the
# release APK is built signed and then re-signed here with apksigner.
#
# Requirements:
#   * build-tools 37.0.0 or newer on PATH (the first release with --hybrid-signer-role)
#   * JDK 24 or newer on PATH - keytool needs it to hold an ML-DSA key and
#     apksigner needs it to sign *and verify* ML-DSA. A JDK 21 fails with
#     "ML-DSA KeyFactory not available".
#
# Usage:
#   ANDROID_KEYSTORE_PASSWORD=... \
#   ANDROID_CLASSICAL_ALIAS=hybrid-classical \
#   ANDROID_PQC_ALIAS=hybrid-pqc \
#     scripts/build/sign_apk_hybrid.sh release.p12 in.apk out.apk
#
# Environment:
#   ANDROID_KEYSTORE_PASSWORD  store password (PKCS12: also the key password)  [required]
#   ANDROID_CLASSICAL_ALIAS    alias of the classical key                      [required]
#   ANDROID_PQC_ALIAS          alias of the ML-DSA key                         [required]
#   ANDROID_ROOT_ALIAS         name of the shared rotation ancestor            [rotation-root]
#   APKSIGNER                  apksigner to run                                [apksigner]
#   KEYTOOL                    keytool to run                                  [next to java]
#   HYBRID_MIN_SDK             first SDK using the v3.2 block                  [37]
#   MIN_SDK_OVERRIDE           pass --min-sdk-version to sign and verify       [from manifest]
#   KEYSTORE                   keystore to read                                [from $1]
#
# Why the rotation lineages exist: apksigner refuses to emit a v3.2 block
# unless both hybrid signers carry a --signer-lineage, and it rejects the pair
# unless the two lineages share their whole history except the leaf
# (SigningCertificateLineage.containsSameHistory compares every certificate but
# the last one). So both chains are rooted at one shared ancestor:
#   rotation-root -> hybrid-classical
#   rotation-root -> hybrid-pqc
# The ancestor never signs an APK; it only makes the two histories agree.
#
# The ancestor has to be a third key. It cannot be one of the two leaves: a
# leaf cannot be its own parent, and apksigner rejects a lineage that contains
# the same certificate twice ("All signing certificates should be unique"), so
# it cannot parent both chains either. If the keystore already holds
# $ANDROID_ROOT_ALIAS we use it; otherwise one is minted into a scratch
# keystore in $TMPDIR and the operator's keystore is never written to. A fresh
# ancestor per run is harmless: the APK's signing identity is the leaf
# certificate, which does not change, and an ancestor is only ever consulted
# when the leaf certificate itself changes.

set -euo pipefail

die() { echo "sign_apk_hybrid: $*" >&2; exit 1; }

KEYSTORE="${1:-${KEYSTORE:-}}"
IN_APK="${2:-}"
OUT_APK="${3:-}"
[ -f "${KEYSTORE:-}" ] || die "keystore not found: '${KEYSTORE}' (arg 1)"
[ -f "$IN_APK" ] || die "input APK not found: '$IN_APK' (arg 2)"
[ -n "$OUT_APK" ] || die "output APK path required (arg 3)"

: "${ANDROID_KEYSTORE_PASSWORD:?set ANDROID_KEYSTORE_PASSWORD}"
: "${ANDROID_CLASSICAL_ALIAS:?set ANDROID_CLASSICAL_ALIAS}"
: "${ANDROID_PQC_ALIAS:?set ANDROID_PQC_ALIAS}"
ROOT_ALIAS="${ANDROID_ROOT_ALIAS:-rotation-root}"
APKSIGNER="${APKSIGNER:-apksigner}"
HYBRID_MIN_SDK="${HYBRID_MIN_SDK:-37}"

command -v "$APKSIGNER" >/dev/null 2>&1 || die "apksigner not on PATH"
command -v java >/dev/null 2>&1 || die "java not on PATH (JDK 24+ required)"

# keytool has to be the one from the JDK that apksigner runs on: a JDK 21 keytool
# cannot even parse an ML-DSA entry. Prefer the JDK that owns `java`.
if [ -z "${KEYTOOL:-}" ]; then
  KEYTOOL="$(dirname "$(command -v java)")/keytool"
  [ -x "$KEYTOOL" ] || KEYTOOL=keytool
fi
command -v "$KEYTOOL" >/dev/null 2>&1 || die "keytool not on PATH (it ships with the JDK)"

# Export so apksigner can read them with --ks-pass env: / --key-pass env:
# rather than putting the password on its command line.
export ANDROID_KEYSTORE_PASSWORD
PW_ENV=env:ANDROID_KEYSTORE_PASSWORD

# PKCS12 keeps the key password equal to the store password, which is what one
# variable assumes. A legacy JKS can hold a different key password per entry, so
# allow it to be supplied separately - it still has to be one value for all three
# aliases, because apksigner takes a single --key-pass per signer and this script
# feeds the same one to each.
KEY_PW_ENV="$PW_ENV"
if [ -n "${ANDROID_KEY_PASSWORD:-}" ]; then
  export ANDROID_KEY_PASSWORD
  KEY_PW_ENV=env:ANDROID_KEY_PASSWORD
fi

# Prove the store opens before using it. keytool writes its failures to stdout,
# so the exit code is the only reliable signal - and "wrong password" and "no
# such alias" would otherwise look identical.
"$KEYTOOL" -list -keystore "$KEYSTORE" -storepass:env ANDROID_KEYSTORE_PASSWORD >/dev/null 2>&1 \
  || die "cannot open '$KEYSTORE' with ANDROID_KEYSTORE_PASSWORD - wrong password, or not a keystore"

MIN_SDK_ARGS=()
if [ -n "${MIN_SDK_OVERRIDE:-}" ]; then
  MIN_SDK_ARGS=(--min-sdk-version "$MIN_SDK_OVERRIDE")
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "sign_apk_hybrid: $(command -v "$APKSIGNER") / $(java -version 2>&1 | head -n1) / $(command -v "$KEYTOOL")"
echo "sign_apk_hybrid: keystore='$KEYSTORE' classical='$ANDROID_CLASSICAL_ALIAS' pqc='$ANDROID_PQC_ALIAS' ancestor='$ROOT_ALIAS'"

# When something cannot be loaded apksigner only names the alias it wanted, not
# the ones that are there - nor whether they hold a key at all. Print the whole
# inventory so the next run is diagnosable.
dump_aliases() {
  echo "sign_apk_hybrid: entries in '$KEYSTORE':" >&2
  "$KEYTOOL" -list -keystore "$KEYSTORE" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>&1 \
    | sed 's/^/  /' >&2 || true
}

# The shared ancestor: reuse the one in the keystore when it is there, otherwise
# mint a throwaway into the scratch dir. $ROOT_KS / $ROOT_*_PW_ENV feed
# rotate_lineage; the operator's keystore stays read-only in both cases.
ROOT_KS="$KEYSTORE"
ROOT_PW_ENV="$PW_ENV"
ROOT_KEY_PW_ENV="$KEY_PW_ENV"

if [ "$ROOT_ALIAS" = "$ANDROID_CLASSICAL_ALIAS" ] || [ "$ROOT_ALIAS" = "$ANDROID_PQC_ALIAS" ]; then
  die "ANDROID_ROOT_ALIAS ('$ROOT_ALIAS') is one of the signing aliases; it must be a separate key. Unset it and one is minted automatically."
fi

if ROOT_ENTRY="$("$KEYTOOL" -list -keystore "$KEYSTORE" -storepass:env ANDROID_KEYSTORE_PASSWORD \
     -alias "$ROOT_ALIAS" 2>/dev/null)"; then
  ROOT_EXISTS=1
else
  ROOT_ENTRY=""
  ROOT_EXISTS=0
fi

if grep -q 'PrivateKeyEntry' <<<"$ROOT_ENTRY"; then
  echo "sign_apk_hybrid: rotation ancestor '$ROOT_ALIAS' found in the keystore"
else
  ROOT_KS="$WORK/rotation-root.p12"
  if [ "$ROOT_EXISTS" = 1 ]; then
    # e.g. a trustedCertEntry: apksigner would say 'does not contain a key'.
    echo "sign_apk_hybrid: '$ROOT_ALIAS' exists but holds no private key - using a scratch ancestor instead"
  else
    echo "sign_apk_hybrid: no '$ROOT_ALIAS' entry in the keystore - minting a throwaway EC P-384 ancestor"
  fi
  "$KEYTOOL" -genkeypair \
    -keystore "$ROOT_KS" -storetype PKCS12 \
    -storepass:env ANDROID_KEYSTORE_PASSWORD -keypass:env ANDROID_KEYSTORE_PASSWORD \
    -alias "$ROOT_ALIAS" -keyalg EC -groupname secp384r1 -validity 10000 \
    -dname "CN=qualcomm-airdrop throwaway rotation ancestor" >/dev/null 2>&1 \
    || { dump_aliases; die "could not mint the throwaway rotation ancestor with keytool"; }
  # The scratch store has one password for both roles, unlike a legacy JKS.
  ROOT_PW_ENV="$PW_ENV"
  ROOT_KEY_PW_ENV="$PW_ENV"
fi

# One lineage per hybrid signer, both rooted at the same ancestor.
rotate_lineage() { # <new-alias> <out-file>
  local new_alias="$1" out="$2"
  "$APKSIGNER" rotate --out "$out" \
    --old-signer --ks "$ROOT_KS" --ks-key-alias "$ROOT_ALIAS" \
      --ks-pass "$ROOT_PW_ENV" --key-pass "$ROOT_KEY_PW_ENV" \
    --new-signer --ks "$KEYSTORE" --ks-key-alias "$new_alias" \
      --ks-pass "$PW_ENV" --key-pass "$KEY_PW_ENV" \
    || { dump_aliases; die "apksigner rotate failed for '$new_alias'"; }
  [ -s "$out" ] || die "apksigner rotate produced no lineage for $new_alias"
}

echo "sign_apk_hybrid: building rotation lineages under alias '$ROOT_ALIAS'"
rotate_lineage "$ANDROID_CLASSICAL_ALIAS" "$WORK/lineage-classical.bin"
rotate_lineage "$ANDROID_PQC_ALIAS" "$WORK/lineage-pqc.bin"

rm -f "$OUT_APK"
echo "sign_apk_hybrid: signing $IN_APK -> $OUT_APK"
# Three signer configs: the first one is the ordinary signer and produces the
# v3.0 / v3.1 block used by every device below the v3.2 platform; the next two
# are the hybrid pair. v3.2 requires both hybrid signers to target the same SDK.
if ! "$APKSIGNER" sign \
  --ks "$KEYSTORE" --ks-key-alias "$ANDROID_CLASSICAL_ALIAS" --ks-pass "$PW_ENV" --key-pass "$KEY_PW_ENV" \
  "${MIN_SDK_ARGS[@]}" \
  --next-signer \
  --ks "$KEYSTORE" --ks-key-alias "$ANDROID_CLASSICAL_ALIAS" --ks-pass "$PW_ENV" --key-pass "$KEY_PW_ENV" \
  --hybrid-signer-role classical --signer-lineage "$WORK/lineage-classical.bin" \
  --next-signer \
  --ks "$KEYSTORE" --ks-key-alias "$ANDROID_PQC_ALIAS" --ks-pass "$PW_ENV" --key-pass "$KEY_PW_ENV" \
  --hybrid-signer-role pqc --signer-lineage "$WORK/lineage-pqc.bin" \
  --hybrid-min-sdk-version "$HYBRID_MIN_SDK" \
  --out "$OUT_APK" "$IN_APK"; then
  rm -f "$OUT_APK"
  dump_aliases
  die "apksigner sign failed"
fi

[ -s "$OUT_APK" ] || die "apksigner reported success but $OUT_APK is missing"

# Verify, and refuse to ship if either half of the story is not there: v3.2 for
# the PQC-capable platform, v3.0 for everything from Android 9 up.
echo "sign_apk_hybrid: verifying"
VERIFY_OUT="$("$APKSIGNER" verify -v --print-certs "${MIN_SDK_ARGS[@]}" "$OUT_APK" 2>&1)" || {
  echo "$VERIFY_OUT" >&2
  dump_aliases
  die "apksigner verify failed"
}
printf '%s\n' "$VERIFY_OUT" | grep -E '^(Verifies|Verified using|Number of signers)' || true
grep -q 'Verified using v3.0\|Verified using v3 scheme (APK Signature Scheme v3): true' <<<"$VERIFY_OUT" \
  || die "no v3.0 signature block: pre-17 devices could not install this APK"
grep -q 'Verified using v3.2 scheme (APK Signature Scheme v3.2): true' <<<"$VERIFY_OUT" \
  || die "no v3.2 hybrid signature block"
grep -q 'V3.2 Hybrid PQC Signer' <<<"$VERIFY_OUT" \
  || die "v3.2 block does not contain a PQC signer"

echo "sign_apk_hybrid: OK"
printf '%s\n' "$VERIFY_OUT" | grep -E 'V3.2 Hybrid (Classical|PQC) Signer: .*certificate (DN|SHA-256)' || true
